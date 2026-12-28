import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'card_list_repository.dart';

/// Keeps the lists in the account, and works without one and without a
/// connection.
///
/// Without an account they stay on this device, and move to the account once
/// there is one. With an account, a step is first kept here and then sent, so it
/// also counts in a shop without reception.
final class SyncedCardListRepository({
  required final RemoteCardLists remote,
  required final AppStorage storage,
  required final String? Function() accountId,
}) implements CardListRepository {
  static const _deviceName = 'card_lists';
  static const _copyName = 'card_lists.account';

  /// What the storage of the device had no room for.
  final Map<String, String> _memory = {};

  /// Goes up when the account's lists are forgotten, so that an answer from
  /// before does not bring them back.
  int _generation = 0;

  /// Why the account did not take the cards from before the sign-in.
  String? _moveProblem;

  /// Whether the server has said during the last [load] what the account has.
  bool _isFresh = false;

  Future<void> _last = Future.value();

  /// Forgets the lists of the account on this device, but not what the server
  /// does not have yet.
  void forgetAccount() {
    _generation++;
    _moveProblem = null;
    _memory.remove(_copyName);
    storage.remove(_copyName);
  }

  /// Whose lists the player uses, also after a session ended by itself.
  String? get _owner {
    final account = accountId();
    final owner = _readCopy()?.owner;
    if (account != null && owner != null && owner != account) {
      // Somebody else has signed in. When their session ends, these must not
      // come back.
      forgetAccount();
    }
    return account ?? owner;
  }

  @override
  Future<ApiResult<CardListsCopy>> load() => _oneAtATime(() async {
    _isFresh = false;
    final account = _owner == null ? null : accountId();
    return account == null ? Ok(_current()) : await _sync(account, _generation);
  });

  Future<ApiResult<CardListsCopy>> _sync(String account, int generation) async {
    // First what waits here: with it, the server's lists are complete.
    final failed = await _sendAll(account, generation);
    if (failed != null) {
      return failed;
    }
    switch (await remote.load()) {
      case _ when _isStale(account, generation):
        return Ok(_current());
      case Ok(:final value):
        _isFresh = true;
        _writeCopy(account, value);
        return await _moveFromDevice(account, generation) ?? Ok(_current());
      case Err(:final error):
        return _isTemporary(error) ? Ok(_current()) : Err(error);
    }
  }

  @override
  Future<ApiResult<CardListsCopy>> change(List<CardStep> steps) {
    for (final step in steps) {
      if (checkListedCardId(step.cardId) case final problem?) {
        return _refuse(problem);
      }
    }
    // Kept before anything is waited for, so the lists always have it.
    final owner = _owner;
    if (owner == null) {
      final lists = _readDevice();
      final next = lists.plus(steps);
      if (next.counts.length > maxListedCards &&
          next.counts.length > lists.counts.length) {
        return _refuse('Your lists can hold at most $maxListedCards cards.');
      }
      return _writeDevice(next)
          ? Future.value(Ok(_current()))
          : _refuse(_noRoom);
    }
    if (!_keepForAccount(owner, steps)) {
      return _refuse(_noRoom);
    }
    final generation = _generation;
    return _oneAtATime(() async {
      if (_isStale(owner, generation)) {
        return Ok(_current());
      }
      return _readDevice().counts.isEmpty
          ? await _sendAll(owner, generation) ?? Ok(_current())
          : await _sync(owner, generation);
    });
  }

  @override
  Future<ApiResult<int>> addMissing(CardLists lists) async {
    final loaded = await load();
    if (loaded case Err(:final error)) {
      return Err(error);
    }
    // A step on top of numbers that nobody knows would change them.
    if (_owner != null && !_isFresh) {
      return Err(
        ApiError(
          code: .serviceUnavailable,
          message:
              'The server did not say which cards your account has. Try again '
              'when you are signed in and connected.',
        ),
      );
    }
    final steps = missingSteps(_current().lists, lists);
    if (steps.isEmpty) {
      return const Ok(0);
    }
    return (await change(steps)).map((_) => steps.length);
  }

  static const _noRoom = 'This device has no room for it.';

  static Future<ApiResult<CardListsCopy>> _refuse(String problem) =>
      Future.value(Err(ApiError(code: .validationFailed, message: problem)));

  Future<T> _oneAtATime<T>(Future<T> Function() run) {
    final result = _last.then((_) => run());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  bool _isStale(String account, int generation) =>
      generation != _generation || accountId() != account;

  /// Adds [steps] to what waits for the server. Returns `false`, and keeps
  /// nothing, if the device has no room.
  ///
  /// A card can still have numbers from before the sign-in. The player sees the
  /// higher ones, so a step counts from there. It then changes the numbers on
  /// the device, which only [_moveFromDevice] gives to the account.
  bool _keepForAccount(String owner, List<CardStep> steps) {
    final account = _accountLists(owner);
    final device = _readDevice();
    final here = <String, CardCounts>{};
    final toSend = <CardStep>[];
    for (final step in steps) {
      final CardStep(:cardId, :owned, :wanted, :toBuy) = step;
      final before = device[cardId];
      final there = account[cardId];
      if (device.counts.containsKey(cardId) && there == const CardCounts()) {
        // All of it stays here. A copy that goes from one list to another would
        // be lost if the account had no room for its half.
        here[cardId] = before.plus(step);
        continue;
      }
      final o = _split(before.owned, there.owned, owned);
      final w = _split(before.wanted, there.wanted, wanted);
      final b = _split(before.toBuy, there.toBuy, toBuy);
      if (device.counts.containsKey(cardId)) {
        here[cardId] = CardCounts(owned: o.here, wanted: w.here, toBuy: b.here);
      }
      toSend.add(
        CardStep(cardId, owned: o.step, wanted: w.step, toBuy: b.step),
      );
    }
    if (here.isNotEmpty && !_writeDevice(device.withCounts(here))) {
      return false;
    }
    _writeUnsent(owner, _readUnsent(owner).plus(toSend));
    return true;
  }

  /// What a [step] makes of a number that is [here] on the device and [there]
  /// in the account: the new number here, and the step for the account.
  static ({int here, int step}) _split(int here, int there, int step) {
    final after = (max(here, there) + step).clamp(0, maxListedCopies);
    return here > there
        ? (here: after, step: min(0, after - there))
        : (here: min(here, after), step: step);
  }

  /// Sends all that waits, in the order it was made. Returns the answer to give
  /// if that did not work, or `null` if it did.
  ///
  /// If the account does not take the cards from before the sign-in, they go
  /// back to the device, and what waits behind them is still sent.
  Future<ApiResult<CardListsCopy>?> _sendAll(
    String account,
    int generation,
  ) async {
    var isMoveRefused = false;
    while (true) {
      final unsent = _readUnsent(account).withRequest();
      final request = unsent.request;
      if (request == null) {
        return isMoveRefused ? Ok(_current()) : null;
      }
      _writeUnsent(account, unsent);
      final result = await remote.change(request);
      if (_isStale(account, generation)) {
        // The steps stay for the next time this account is here.
        return Ok(_current());
      }
      if (result case Err(:final error) when _isTemporary(error)) {
        return Ok(_current());
      }
      // Another tab can have finished the same request, and begun the next. A
      // refused one goes too, or it would block all that comes after it.
      final now = _readUnsent(account);
      if (now.request?.id == request.id) {
        _writeUnsent(account, _Unsent(null, now.next));
        if ((result, now.fromDevice) case (Err(), final cards?)) {
          _putBack(account, cards);
        }
      }
      switch (result) {
        case Ok(:final value):
          _writeCopy(account, value);
        case Err(:final error) when unsent.fromDevice != null:
          _moveProblem = error.message;
          isMoveRefused = true;
        case Err(:final error):
          return Err(error);
      }
    }
  }

  /// Gives [cards] back to the device, with the steps that were made meanwhile.
  void _putBack(String account, CardLists cards) {
    final next = _readUnsent(account).next;
    bool isBack(CardStep step) => cards.counts.containsKey(step.cardId);
    _writeUnsent(
      account,
      _Unsent(null, [...next.where((step) => !isBack(step))]),
    );
    _writeDevice(_merged(_readDevice(), cards));
    _keepForAccount(account, [...next.where(isBack)]);
  }

  /// Gives the account what the player listed before signing in. A card that is
  /// in both gets the higher numbers.
  ///
  /// It goes the same way as every other step, so it counts once, and a tap
  /// meanwhile goes on top of it.
  Future<ApiResult<CardListsCopy>?> _moveFromDevice(
    String account,
    int generation,
  ) async {
    while (true) {
      final device = _readDevice();
      final unsent = _readUnsent(account);
      if (device.counts.isEmpty) {
        return null;
      }
      if (unsent.request == null) {
        final lists = _accountLists(account);
        final merged = _merged(lists, device);
        final cards = [...device.counts.keys.take(maxCardListChanges)];
        final steps = [
          for (final cardId in cards)
            if (CardStep.between(cardId, lists[cardId], merged[cardId])
                case final step when !step.isEmpty)
              step,
        ];
        final move = _Unsent(
          ChangeCardListsRequest(id: _newId(), steps: steps),
          unsent.next,
          fromDevice: CardLists({
            for (final cardId in cards) cardId: device[cardId],
          }),
        );
        if (steps.isNotEmpty && !_writeUnsent(account, move)) {
          // Only in memory they would be lost with the page.
          _writeUnsent(account, unsent);
          _moveProblem = _noRoom;
          return Ok(_current());
        }
        _writeDevice(
          device.withCounts({
            for (final cardId in cards) cardId: const CardCounts(),
          }),
        );
      }
      if (await _sendAll(account, generation) case final failed?) {
        return failed;
      }
    }
  }

  static CardLists _merged(CardLists account, CardLists device) =>
      account.withCounts({
        for (final MapEntry(:key, :value) in device.counts.entries)
          key: _higher(account[key], value),
      });

  static CardCounts _higher(CardCounts a, CardCounts b) => CardCounts(
    owned: max(a.owned, b.owned),
    wanted: max(a.wanted, b.wanted),
    toBuy: max(a.toBuy, b.toBuy),
  );

  /// The lists of [owner] as the server last had them, with all that waits on
  /// top.
  CardLists _accountLists(String owner) {
    final copy = _readCopy();
    final lists = copy != null && copy.owner == owner
        ? copy.lists
        : CardLists();
    final unsent = _readUnsent(owner);
    return lists.plus([...?unsent.request?.steps, ...unsent.next]);
  }

  /// What the player sees.
  CardListsCopy _current() {
    final owner = _owner;
    final device = _readDevice();
    return owner == null
        ? CardListsCopy(device)
        : CardListsCopy(
            _merged(_accountLists(owner), device),
            isSynced: _readUnsent(owner).isEmpty && device.counts.isEmpty,
            moveProblem: device.counts.isEmpty ? null : _moveProblem,
          );
  }

  static bool _isTemporary(ApiError error) => switch (error.code) {
    .networkError ||
    .serviceUnavailable ||
    .notFound ||
    .internalError ||
    .unauthorized ||
    .rateLimited => true,
    .badRequest || .forbidden || .conflict || .validationFailed => false,
  };

  /// Never one that was there before, on any device.
  static String _newId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  CardLists _readDevice() =>
      _decode(
        storage.read(_deviceName),
        (json) => CardListsDto.fromJson(json).lists,
      ) ??
      CardLists();

  bool _writeDevice(CardLists lists) {
    if (lists == CardLists()) {
      storage.remove(_deviceName);
      return true;
    }
    return storage.write(
      _deviceName,
      jsonEncode(CardListsDto(lists: lists).toJson()),
    );
  }

  ({String owner, CardLists lists})? _readCopy() => _decode(
    _memory[_copyName] ?? storage.read(_copyName),
    (json) => (
      owner: json['owner']! as String,
      lists: CardListsDto.fromJson(json).lists,
    ),
  );

  void _writeCopy(String owner, CardLists lists) => _write(_copyName, {
    ...CardListsDto(lists: lists).toJson(),
    'owner': owner,
  });

  static String _unsentName(String owner) => 'card_lists.unsent.$owner';

  _Unsent _readUnsent(String owner) =>
      _decode(
        _memory[_unsentName(owner)] ?? storage.read(_unsentName(owner)),
        _Unsent.fromJson,
      ) ??
      const _Unsent(null, []);

  /// Returns whether it also outlasts the page.
  bool _writeUnsent(String owner, _Unsent unsent) {
    if (unsent.isEmpty) {
      _memory.remove(_unsentName(owner));
      storage.remove(_unsentName(owner));
      return true;
    }
    return _write(_unsentName(owner), unsent.toJson());
  }

  bool _write(String name, Map<String, Object?> json) {
    final text = jsonEncode(json);
    if (storage.write(name, text)) {
      _memory.remove(name);
      return true;
    }
    _memory[name] = text;
    return false;
  }

  static T? _decode<T>(String? text, T Function(Map<String, Object?>) read) {
    if (text == null) {
      return null;
    }
    try {
      return read(jsonDecode(text) as Map<String, Object?>);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }
}

/// Steps that the server has not confirmed.
///
/// Those of [request] were sent, and may have arrived although no answer came.
/// So it is sent again exactly as it was, and later steps wait in [next]. If it
/// moves cards from before the sign-in, [fromDevice] has their numbers on the
/// device, for the case that the account does not take them.
final class const _Unsent(
  final ChangeCardListsRequest? request,
  final List<CardStep> next, {
  final CardLists? fromDevice,
}) {
  factory _Unsent.fromJson(Map<String, Object?> json) => _Unsent(
    switch (json['request']) {
      null => null,
      final request => ChangeCardListsRequest.fromJson(
        request as Map<String, Object?>,
      ),
    },
    [
      for (final step in json['next']! as List<Object?>)
        CardStep.fromJson(step! as Map<String, Object?>),
    ],
    fromDevice: switch (json['fromDevice']) {
      null => null,
      final lists => CardListsDto.fromJson(lists as Map<String, Object?>).lists,
    },
  );

  bool get isEmpty => request == null && next.isEmpty;

  /// With [steps] after the others. Several steps of one card become one.
  _Unsent plus(List<CardStep> steps) {
    int add(int a, int b) => (a + b).clamp(-maxListedCopies, maxListedCopies);
    final byCard = {for (final step in next) step.cardId: step};
    for (final step in steps) {
      final earlier = byCard[step.cardId] ?? CardStep(step.cardId);
      byCard[step.cardId] = CardStep(
        step.cardId,
        owned: add(earlier.owned, step.owned),
        wanted: add(earlier.wanted, step.wanted),
        toBuy: add(earlier.toBuy, step.toBuy),
      );
    }
    return _Unsent(request, [
      for (final step in byCard.values)
        if (!step.isEmpty) step,
    ], fromDevice: fromDevice);
  }

  /// With a [request], if there is anything to send.
  _Unsent withRequest() => request != null || next.isEmpty
      ? this
      : _Unsent(
          ChangeCardListsRequest(
            id: SyncedCardListRepository._newId(),
            steps: [...next.take(maxCardListChanges)],
          ),
          [...next.skip(maxCardListChanges)],
        );

  Map<String, Object?> toJson() => {
    'request': request?.toJson(),
    'fromDevice': switch (fromDevice) {
      null => null,
      final lists => CardListsDto(lists: lists).toJson(),
    },
    'next': [for (final step in next) step.toJson()],
  };
}
