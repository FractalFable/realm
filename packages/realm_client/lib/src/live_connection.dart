import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:web_socket/web_socket.dart';

/// What a [LiveConnection] has to say.
@immutable
sealed class LiveSignal {
  const LiveSignal();
}

/// The connection works from now on. Fetch the current state, because nobody
/// knows what happened before.
final class LiveConnected extends LiveSignal {
  /// Creates the signal.
  const LiveConnected();
}

/// There is no connection. It comes again after every try that fails, and is a
/// good moment to fetch the current state without one.
final class LiveLost extends LiveSignal {
  /// Creates the signal.
  const LiveLost();
}

/// The server says that something has happened.
final class LiveReceived extends LiveSignal {
  /// Creates a signal for [event].
  const LiveReceived(this.event);

  /// What happened.
  final LiveEvent event;

  @override
  bool operator ==(Object other) =>
      other is LiveReceived && other.event == event;

  @override
  int get hashCode => event.hashCode;
}

/// Listens for [LiveEvent]s at [path], and connects again by itself.
class LiveConnection {
  /// Creates a connection to the server named by [config]. It opens when
  /// somebody listens to [signals].
  ///
  /// If the server says nothing for [silence], the connection counts as dead,
  /// because a browser does not notice when the Wi-Fi is gone.
  LiveConnection({
    required ClientEndpointConfig config,
    required this.path,
    this.silence = const Duration(seconds: 60),
    this._connect = WebSocket.connect,
    Random? random,
  }) : _url = _socketUrl(config.endpoint(path)),
       _random = random ?? Random();

  /// Where the server's hub is.
  final String path;

  /// How long the server can say nothing.
  final Duration silence;

  final Uri _url;
  final Future<WebSocket> Function(Uri url) _connect;
  final Random _random;

  late StreamController<LiveSignal> _signals = _newSignals();

  StreamController<LiveSignal> _newSignals() => StreamController(
    onListen: () => unawaited(_open()),
    onCancel: () {
      _stop();
      _failures = 0;
      // The old one lets nobody in again, such as after the next sign-in.
      _signals = _newSignals();
    },
  );

  WebSocket? _socket;
  StreamSubscription<WebSocketEvent>? _events;
  Timer? _timer;
  int _failures = 0;

  /// Goes up with every try, so that a late answer to an old one is dropped.
  int _turn = 0;

  /// What the server should know about this screen.
  String? _said;

  /// Tells the server [text], now or as soon as there is a connection, and
  /// again on each new one. A later text replaces it.
  void say(String text) {
    _said = text;
    _tell();
  }

  void _tell() {
    if (_said case final text?) {
      try {
        _socket?.sendText(text);
        // The browser and the server's own library throw different things.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        // It is closed, which arrives as an event of its own.
      }
    }
  }

  /// What happens. Only one can listen at a time. The connection ends when they
  /// stop, and whoever asks for this and listens after that opens a new one.
  Stream<LiveSignal> get signals => _signals.stream;

  /// How long to wait after so many [failures] in a row. Not every screen waits
  /// equally long, so that they do not all come back at the same moment.
  Duration _pause(int failures) {
    final longest = min(30000, 1000 << min(failures - 1, 5));
    return Duration(milliseconds: longest ~/ 2 + _random.nextInt(longest ~/ 2));
  }

  Future<void> _open() async {
    final turn = ++_turn;
    _waitFor(silence, _lose);
    try {
      final socket = await _connect(_url);
      if (turn != _turn) {
        return _close(socket);
      }
      _socket = socket;
      _tell();
      var isConnected = false;
      _events = socket.events.listen(
        (event) {
          switch (event) {
            case TextDataReceived(:final text):
              _waitFor(silence, _lose);
              if (!isConnected) {
                isConnected = true;
                _failures = 0;
                _signals.add(const LiveConnected());
              }
              final live = _read(text);
              if (live != null && live.type != LiveEvent.heartbeat) {
                _signals.add(LiveReceived(live));
              }
            case CloseReceived():
              _lose();
            case BinaryDataReceived():
              break;
          }
        },
        onError: (Object _) => _lose(),
        onDone: _lose,
      );
      // The browser and the server's own library throw different things.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      if (turn == _turn) {
        _lose();
      }
    }
  }

  void _lose() {
    _stop();
    _signals.add(const LiveLost());
    _waitFor(_pause(++_failures), () => unawaited(_open()));
  }

  void _stop() {
    _turn++;
    _timer?.cancel();
    unawaited(_events?.cancel());
    _events = null;
    if (_socket case final socket?) {
      _close(socket);
    }
    _socket = null;
  }

  void _waitFor(Duration time, void Function() then) {
    _timer?.cancel();
    _timer = Timer(time, then);
  }

  /// It may be closed already, and that is fine.
  static void _close(WebSocket socket) =>
      unawaited(socket.close().then<void>((_) {}, onError: (Object _) {}));

  /// The event in [text], or `null` if this version does not understand it.
  static LiveEvent? _read(String text) {
    try {
      return switch (jsonDecode(text)) {
        final Map<String, Object?> json => LiveEvent.fromJson(json),
        _ => null,
      };
    } on FormatException {
      return null;
      // Realm's fromJson factories report bad data this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    }
  }

  static Uri _socketUrl(Uri url) =>
      url.replace(scheme: url.isScheme('https') ? 'wss' : 'ws');
}
