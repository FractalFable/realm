import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../crypto/vault_crypto.dart';
import '../repositories/encrypted_vault_store.dart';
import '../repositories/offline_copy.dart';
import '../repositories/outbox.dart';
import '../repositories/sealed_settings.dart';
import '../repositories/vault_repository.dart';

/// Why a form of the vault was refused.
enum VaultProblem {
  /// The passphrase does not open the vault.
  wrongPassphrase,

  /// The recovery key does not open the vault.
  wrongRecoveryKey,

  /// The new passphrase is too short.
  tooShort,

  /// The new passphrase is too long.
  tooLong,

  /// Everybody knows the new passphrase.
  tooCommon,

  /// The keys were changed somewhere else meanwhile.
  changedElsewhere,

  /// The server did not answer.
  unreachable,

  /// The server did not say whether it has the new keys. Until it does, either
  /// the old or the new ones may count.
  unsure,
}

/// How far the vault is open.
@immutable
sealed class VaultState {
  const VaultState();
}

/// The server has not said yet whether there is a vault.
final class VaultLoading extends VaultState {
  /// Creates a loading state.
  const VaultLoading();
}

/// The server could not say.
final class VaultFailure extends VaultState {
  /// Creates a failure.
  const VaultFailure();
}

/// There is no vault yet.
final class VaultMissing extends VaultState {
  /// Creates a state that asks for a first passphrase.
  const VaultMissing({this.isBusy = false, this.problem});

  /// Whether the vault is being made.
  final bool isBusy;

  /// Why the last try failed.
  final VaultProblem? problem;
}

/// The vault needs its passphrase or recovery key.
final class VaultLocked extends VaultState {
  /// Creates a locked state.
  const VaultLocked({
    this.isBusy = false,
    this.problem,
    this.isOffline = false,
  });

  /// Whether the vault is being opened.
  final bool isBusy;

  /// Why the last try failed.
  final VaultProblem? problem;

  /// Whether the server could not be reached, so that the notes would come from
  /// the copy on this device.
  final bool isOffline;
}

/// The person has to write down the recovery key.
///
/// It is the only secret in a state, because the screen has to show it.
final class VaultRecoveryKeyShown extends VaultState {
  /// Creates a state that shows [recoveryKey].
  const VaultRecoveryKeyShown(this.recoveryKey);

  /// The key, in groups of 4 characters.
  final String recoveryKey;

  @override
  String toString() => 'VaultRecoveryKeyShown';
}

/// The notes can be read.
final class VaultOpen extends VaultState {
  /// Creates an open state.
  const VaultOpen(this.store, this.settings);

  /// The notes.
  final LocalVaultStore store;

  /// What only this device knows.
  final PrivateSettings settings;
}

/// Sets up, opens, and locks the vault of whoever is signed in.
///
/// Passphrases and keys go through its methods and never into a log. The key
/// lives until [lock] or [close].
class VaultCubit(
  final VaultRepository _repository,
  final DeviceStorage _storage, {

  /// Called when the server says that nobody is signed in.
  final void Function()? _onSignedOut,

  /// What this device keeps for when there is no connection.
  final OfflineCopy? _copy,
  final DateTime Function() _now = DateTime.now,
}) extends Cubit<VaultState> {
  this : super(const VaultLoading());

  VaultKeysDto? _keys;

  /// Whether [_keys] come from the copy, because the server did not answer.
  bool _isOffline = false;
  EncryptedVaultStore? _store;
  SealedSettings? _settings;

  /// A vault that was sent, but got no answer. The server may have it, or get it
  /// late, and then only this one still knows its recovery key.
  NewVaultKeys? _unanswered;

  /// The last try of [changeKeys], if it got no answer.
  ({VaultKeysDto keys, bool hasNewRecoveryKey})? _unansweredChange;

  /// New recovery keys that were sent but not shown yet, by their seals. They
  /// stay while the vault is locked: if the server has one of them after all,
  /// nobody else knows it, so the next [unlock] shows it.
  final Map<SealedKeyDto, String> _unseen = {};
  Future<VaultProblem?>? _changing;

  /// Asks the server whether there is a vault.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const VaultLoading());
    final result = await _fetchKeys();
    if (isClosed) {
      return;
    }
    switch (result) {
      case Ok(value: final keys):
        _keys = keys;
        emit(keys == null ? const VaultMissing() : _locked());
      case Err(:final error):
        _noteSignedOut(error);
        emit(const VaultFailure());
    }
  }

  VaultLocked _locked({bool isBusy = false, VaultProblem? problem}) =>
      VaultLocked(isBusy: isBusy, problem: problem, isOffline: _isOffline);

  /// Asks the server for the keys, or this device if it cannot be reached.
  ///
  /// Only for opening the vault. To change the keys takes the server's answer.
  Future<ApiResult<VaultKeysDto?>> _fetchKeys() async {
    final kept = await _copy?.keys();
    final answer = _repository.fetchKeys();
    final result = kept == null ? await answer : await soon(answer);
    _isOffline = false;
    switch (result) {
      case Ok(value: final keys) when !isClosed:
        await _copy?.saveKeys(keys);
      case Err(:final error) when kept != null && isUnreachable(error):
        _isOffline = true;
        return Ok(kept);
      case _:
    }
    return result;
  }

  /// Makes a new vault with [passphrase], and shows its recovery key.
  Future<void> create(String passphrase) async {
    if (state case VaultMissing(isBusy: false)) {
      final weak = checkPassphrase(passphrase);
      if (weak != null) {
        emit(VaultMissing(problem: weak));
        return;
      }
      emit(const VaultMissing(isBusy: true));
      final before = _unanswered;
      await _letTheScreenDraw();
      if (isClosed) {
        before?.key.destroy();
        return;
      }
      final made = before ?? await VaultKey.create(passphrase);
      try {
        await _send(made, before == null ? null : passphrase);
      } finally {
        if (isClosed) {
          made.key.destroy();
        }
      }
    }
  }

  /// Sends the vault that was made, and gives it `otherPassphrase`, because
  /// the person may have picked another one since the last try.
  Future<void> _send(NewVaultKeys made, String? otherPassphrase) async {
    if (isClosed) {
      return; // Nobody could see its recovery key.
    }
    _unanswered = made;
    var (:problem, :current) = await _save(made.keys);
    // An earlier try may have arrived after all, even with the next passphrase.
    if (current?.vaultId == made.keys.vaultId) {
      problem = null;
      if (otherPassphrase != null && !isClosed) {
        final next = await made.key.withPassphrase(current!, otherPassphrase);
        if (isClosed) {
          return;
        }
        (:problem, :current) = await _save(next);
      }
    }
    if (isClosed) {
      return;
    }
    switch (problem) {
      case null:
        _unanswered = null;
        _enter(current!, made.key, recoveryKey: made.recoveryKey);
      case .changedElsewhere
          when current != null && current.vaultId != made.keys.vaultId:
        _unanswered = null;
        made.key.destroy();
        await load(); // Another tab was faster, so that vault counts.
      case _:
        emit(const VaultMissing(problem: .unreachable));
    }
  }

  /// Saves [next]. Without a clear answer, it looks what the server has now.
  ///
  /// The problem is `null` once [next] counts. `current` is what the server
  /// has, if it said so.
  Future<({VaultProblem? problem, VaultKeysDto? current})> _save(
    VaultKeysDto next,
  ) async {
    final result = await _repository.saveKeys(next);
    if (result case Err(:final error)) {
      _noteSignedOut(error);
      if (error.code == .unauthorized) {
        return (problem: VaultProblem.unreachable, current: null);
      }
      // A conflict can be about these very keys, from a try that came late.
      final current = (await _repository.fetchKeys()).valueOrNull;
      if (current == next && !isClosed) {
        await _copy?.saveKeys(next);
      }
      return (
        problem: current == next
            ? null
            : error.code == .conflict
            ? VaultProblem.changedElsewhere
            : VaultProblem.unsure,
        current: current,
      );
    }
    if (!isClosed) {
      await _copy?.saveKeys(next);
    }
    return (problem: null, current: next);
  }

  /// Opens the vault.
  Future<void> unlock(String passphrase) => _openWith(
    (keys) async => passphrase.isEmpty
        ? null
        : await VaultKey.openWithPassphrase(keys, passphrase),
    ifWrong: .wrongPassphrase,
  );

  /// Opens the vault with the recovery key, and gives it a new passphrase.
  ///
  /// The recovery key keeps working.
  Future<void> recover(String recoveryKey, String newPassphrase) async {
    final weak = checkPassphrase(newPassphrase);
    if (weak != null) {
      if (state is VaultLocked) {
        emit(_locked(problem: weak));
      }
      return;
    }
    await _openWith(
      (keys) => VaultKey.openWithRecoveryKey(keys, recoveryKey),
      ifWrong: .wrongRecoveryKey,
      renew: (key, keys) => key.withPassphrase(keys, newPassphrase),
    );
  }

  Future<void> _openWith(
    Future<VaultKey?> Function(VaultKeysDto keys) open, {
    required VaultProblem ifWrong,
    Future<VaultKeysDto> Function(VaultKey key, VaultKeysDto keys)? renew,
  }) async {
    if (state is! VaultLocked || (state as VaultLocked).isBusy) {
      return;
    }
    emit(_locked(isBusy: true));
    await _letTheScreenDraw();
    // The passphrase may have changed on another device since the page loaded.
    // A new one needs the server, so the copy is no help then.
    switch (await (renew == null ? _fetchKeys() : _repository.fetchKeys())) {
      case Ok(value: final keys?):
        _keys = keys;
        // Then the server has answered, whatever it was before.
        _isOffline = _isOffline && renew == null;
      case Ok():
        if (!isClosed) {
          await load(); // The operator has deleted the vault.
        }
        return;
      case Err(:final error):
        if (!isClosed) {
          _noteSignedOut(error);
          emit(_locked(problem: _problem(error)));
        }
        return;
    }
    var keys = _keys!;
    final key = await open(keys);
    if (key == null) {
      if (!isClosed) {
        emit(_locked(problem: ifWrong));
      }
      return;
    }
    if (renew != null) {
      final next = await renew(key, keys);
      final (:problem, current: _) = isClosed
          ? (problem: VaultProblem.unreachable, current: null)
          : await _save(next);
      if (problem != null) {
        key.destroy();
        if (!isClosed) {
          emit(_locked(problem: problem));
        }
        return;
      }
      keys = next;
    }
    _enter(keys, key);
  }

  void _enter(VaultKeysDto keys, VaultKey key, {String? recoveryKey}) {
    if (isClosed) {
      key.destroy();
      return;
    }
    recoveryKey ??= _takeUnseen(keys);
    _keys = keys;
    _store = EncryptedVaultStore(
      key,
      _repository,
      Outbox(_storage, keys.vaultId),
      now: _now,
      onSignedOut: _onSignedOut,
      copy: _copy,
      opensOffline: _isOffline,
    );
    _settings = SealedSettings(key, _storage);
    emit(
      recoveryKey == null
          ? VaultOpen(_store!, _settings!)
          : VaultRecoveryKeyShown(recoveryKey),
    );
  }

  /// Goes on to the notes, once the recovery key is written down.
  void confirmRecoveryKey() {
    if (state is VaultRecoveryKeyShown) {
      emit(VaultOpen(_store!, _settings!));
    }
  }

  /// Gives the open vault a [newPassphrase], or keeps the [current] one, and
  /// with [newRecoveryKey] another recovery key, which it then shows.
  ///
  /// Returns why it was refused, or `null`. Asks for the current passphrase, so
  /// that nobody at a device that was left open can take the vault over.
  Future<VaultProblem?> changeKeys({
    required String current,
    String? newPassphrase,
    bool newRecoveryKey = false,
  }) => _changing ??= _changeKeys(
    current: current,
    newPassphrase: newPassphrase,
    newRecoveryKey: newRecoveryKey,
  ).whenComplete(() => _changing = null);

  Future<VaultProblem?> _changeKeys({
    required String current,
    required String? newPassphrase,
    required bool newRecoveryKey,
  }) async {
    final weak = newPassphrase == null ? null : checkPassphrase(newPassphrase);
    if (weak != null) {
      return weak;
    }
    final fetched = await _repository.fetchKeys();
    if (fetched case Err(:final error)) {
      _noteSignedOut(error);
      return _problem(error);
    }
    final keys = fetched.valueOrNull;
    if (keys == null) {
      return .changedElsewhere;
    }
    final passphrase = newPassphrase ?? current;
    if (await _isRetry(keys, passphrase, newRecoveryKey: newRecoveryKey)) {
      // Not made anew: the last try may have arrived, or still be on its way.
      return await _finishChange(_unansweredChange!);
    }
    final key = current.isEmpty
        ? null
        : await VaultKey.openWithPassphrase(keys, current);
    if (key == null) {
      return .wrongPassphrase;
    }
    try {
      if (newRecoveryKey) {
        final next = await key.withNewRecoveryKey(keys, passphrase);
        _unseen[next.keys.recoveryKey] = next.recoveryKey;
        return await _finishChange((keys: next.keys, hasNewRecoveryKey: true));
      }
      return await _finishChange((
        keys: await key.withPassphrase(keys, passphrase),
        hasNewRecoveryKey: false,
      ));
    } finally {
      key.destroy();
    }
  }

  /// Whether the last change got no answer, still fits on [stored], and is the
  /// one that the person wants now.
  Future<bool> _isRetry(
    VaultKeysDto stored,
    String passphrase, {
    required bool newRecoveryKey,
  }) async {
    final last = _unansweredChange;
    if (last == null ||
        last.hasNewRecoveryKey != newRecoveryKey ||
        // It has been shown since, so now the person wants yet another one.
        newRecoveryKey && !_unseen.containsKey(last.keys.recoveryKey) ||
        last.keys != stored && last.keys.revision != stored.revision + 1) {
      return false;
    }
    final key = await VaultKey.openWithPassphrase(last.keys, passphrase);
    key?.destroy();
    return key != null;
  }

  Future<VaultProblem?> _finishChange(
    ({VaultKeysDto keys, bool hasNewRecoveryKey}) change,
  ) async {
    if (isClosed) {
      return .unreachable; // Nobody could see the new recovery key.
    }
    _unansweredChange = change;
    final (:problem, current: _) = await _save(change.keys);
    if (problem != .unsure) {
      _unansweredChange = null;
    }
    if (problem == null) {
      _keys = change.keys;
      if (!isClosed) {
        // Perhaps from an earlier try that arrived after all.
        if (_takeUnseen(change.keys) case final recoveryKey?) {
          emit(VaultRecoveryKeyShown(recoveryKey));
        }
      }
    }
    return problem;
  }

  /// The recovery key of [keys], if nobody has seen it. The others stay: one of
  /// them may still arrive on top of [keys].
  String? _takeUnseen(VaultKeysDto keys) => _unseen.remove(keys.recoveryKey);

  /// Forgets the key. What was not sent yet stays on this device, encrypted.
  ///
  /// It waits for [changeKeys], and does nothing while a recovery key is on the
  /// screen, because nobody could see that one again.
  Future<void> lock() async {
    await _changing;
    if (isClosed || state is VaultRecoveryKeyShown) {
      return;
    }
    if (_store case final store?) {
      _settings?.close();
      _settings = null;
      _store = null;
      _isOffline = store.isOffline;
      emit(_locked());
      await store.close();
    }
  }

  void _noteSignedOut(ApiError error) {
    if (error.code == .unauthorized) {
      _onSignedOut?.call();
    }
  }

  @override
  Future<void> close() async {
    _settings?.close();
    _settings = null;
    final store = _store;
    _store = null;
    if (state case VaultMissing(isBusy: false)) {
      _unanswered?.key.destroy(); // Otherwise [create] does it.
    }
    _unanswered = null;
    _unansweredChange = null;
    _unseen.clear();
    await super.close();
    await store?.close();
  }

  static VaultProblem _problem(ApiError error) =>
      error.code == .conflict ? .changedElsewhere : .unreachable;

  /// Argon2id keeps the browser busy, so the screen first has to show that.
  static Future<void> _letTheScreenDraw() =>
      Future<void>.delayed(const Duration(milliseconds: 50));
}

/// Why [passphrase] is too weak for a vault, or `null`. The same rules as for
/// the password of an account.
VaultProblem? checkPassphrase(String passphrase) =>
    switch (checkNewPassword(passphrase)) {
      null => null,
      .tooShort => .tooShort,
      .tooLong => .tooLong,
      .tooCommon => .tooCommon,
    };
