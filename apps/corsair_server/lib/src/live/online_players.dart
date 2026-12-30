import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart' show Ok;
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'inbound_limits.dart';

/// Knows who has the app open, and where in it they are.
///
/// Whoever is connected to the live-updates socket is online. Nothing of it is
/// kept: after a restart of the server, the devices come back by themselves and
/// say it again.
class OnlinePlayers({
  /// The names of accounts.
  required final Future<Map<String, String>> Function(Iterable<String> ids)
  _findHandles,

  /// The names of those that accounts have an unfinished match against.
  required final Future<Map<String, String>> Function(Iterable<String> ids)
  _findOpponents,

  /// The list has changed.
  final void Function()? _onChanged,

  /// As in `MatchSocketHub`.
  final Duration sessionCheck = const Duration(seconds: 30),

  /// How long changes are collected before [_onChanged] tells of them, so that
  /// nobody can make all devices ask all the time.
  final Duration pause = const Duration(milliseconds: 300),
}) {
  static const _maxMessageBytes = 256;

  /// Those that said something last are at the end.
  final List<_Device> _devices = [];
  Timer? _telling;

  /// Registers [listOnlinePlayers] on [app].
  void register(RelicApp app, AuthService auth) => app.handleAs(
    listOnlinePlayers,
    SessionAuthenticator.anyone(auth),
    (_, current, _) async => Ok(await listFor(current.details.accountId)),
  );

  /// A device of [accountId] has connected.
  LiveScreen add(String accountId, Future<bool> Function() isSignedIn) {
    final device = _Device(accountId);
    _devices.add(device);
    device.check = Timer.periodic(
      sessionCheck,
      (_) => unawaited(_checkSession(device, isSignedIn)),
    );
    _tell();
    return LiveScreen(
      onText: (text) => _onText(device, text),
      onGone: () => _remove(device),
    );
  }

  /// Everybody who is online, as [accountId] sees it.
  Future<OnlinePlayersResponse> listFor(String accountId) async {
    // Of somebody with several devices, the one that said something last counts.
    final places = {
      for (final device in _devices) device.accountId: device.place,
    };
    final (handles, opponents) = await (
      _findHandles(places.keys),
      _findOpponents([
        for (final MapEntry(:key, :value) in places.entries)
          if (value == .table) key,
      ]),
    ).wait;
    final players = [
      for (final MapEntry(key: id, value: place) in places.entries)
        OnlinePlayerDto(
          accountId: id,
          handle: handles[id] ?? 'Player',
          place: place,
          opponentHandle: opponents[id],
          isYou: id == accountId,
        ),
    ];
    return OnlinePlayersResponse(
      players: players
        ..sort(
          (a, b) => a.isYou != b.isYou
              ? (a.isYou ? -1 : 1)
              : a.handle.toLowerCase().compareTo(b.handle.toLowerCase()),
        ),
    );
  }

  void _onText(_Device device, String text) {
    if (exceedsUtf8Bytes(text, _maxMessageBytes)) return;
    final PlayerPlace place;
    try {
      place = PlayerPlaceMessage.fromJson(
        jsonDecode(text) as Map<String, Object?>,
      ).place;
      // Decoders report it as an exception, an ArgumentError, or a TypeError.
    } on Object {
      return;
    }
    // It can have been taken off the list since.
    if (!_devices.remove(device)) return;
    _devices.add(device..place = place);
    _tell();
  }

  /// Somebody who was removed is not online, even if their device still listens.
  Future<void> _checkSession(
    _Device device,
    Future<bool> Function() isSignedIn,
  ) async {
    try {
      if (!await isSignedIn()) _remove(device);
    } on Object catch (e) {
      // The database may be away for a moment. The next check decides.
      stderr.writeln('online_players_session: ${e.runtimeType}');
    }
  }

  void _remove(_Device device) {
    device.check?.cancel();
    if (_devices.remove(device)) _tell();
  }

  void _tell() => _telling ??= Timer(pause, () {
    _telling = null;
    _onChanged?.call();
  });

  /// Stops all timers.
  void close() {
    _telling?.cancel();
    for (final device in _devices) {
      device.check?.cancel();
    }
    _devices.clear();
  }
}

final class _Device(final String accountId) {
  PlayerPlace place = .other;
  Timer? check;
}
