import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Runs the quiz of the venue.
abstract interface class TriviaHostRepository {
  /// Fetches the quiz that is on, or was until a moment ago.
  Future<ApiResult<TriviaStateDto>> fetch();

  /// Opens a quiz.
  Future<ApiResult<void>> start(StartTriviaRequest request);

  /// Moves the quiz on.
  Future<ApiResult<void>> advance(AdvanceTriviaRequest request);

  /// Ends the quiz early.
  Future<ApiResult<void>> end(String gameId);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiTriviaHostRepository implements TriviaHostRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiTriviaHostRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<TriviaStateDto>> fetch() =>
      _api.call(getTriviaGame, const EmptyPayload());

  @override
  Future<ApiResult<void>> start(StartTriviaRequest request) =>
      _api.call(startTrivia, request);

  @override
  Future<ApiResult<void>> advance(AdvanceTriviaRequest request) =>
      _api.call(advanceTrivia, request);

  @override
  Future<ApiResult<void>> end(String gameId) =>
      _api.call(endTrivia, EndTriviaRequest(gameId));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Plays a quiz from a script. For tests and previews.
class FakeTriviaHostRepository implements TriviaHostRepository {
  /// Creates a fake that shows [game], and after each step what is next in
  /// [script].
  FakeTriviaHostRepository({this.game, List<TriviaGameDto?> script = const []})
    : script = [...script];

  /// The quiz as it is now.
  TriviaGameDto? game;

  /// What the next calls that change the quiz make of it.
  final List<TriviaGameDto?> script;

  /// What was asked, except for the quiz itself.
  final List<Object> requests = [];

  /// The answers to the next calls, whatever they are: an error, or `null` if
  /// the call works.
  final List<ApiError?> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the quiz was fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final value = error == null ? run() : null;
    await delay;
    return error == null ? Ok(value as T) : Err(error);
  }

  Future<ApiResult<void>> _step(Object request) {
    requests.add(request);
    return _answer<void>(() => game = script.removeAt(0));
  }

  @override
  Future<ApiResult<TriviaStateDto>> fetch() {
    fetches++;
    return _answer(() => TriviaStateDto(game));
  }

  @override
  Future<ApiResult<void>> start(StartTriviaRequest request) => _step(request);

  @override
  Future<ApiResult<void>> advance(AdvanceTriviaRequest request) =>
      _step(request);

  @override
  Future<ApiResult<void>> end(String gameId) => _step(gameId);

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
