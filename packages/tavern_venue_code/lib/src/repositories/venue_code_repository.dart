import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and changes the code that guests need to order at a table.
abstract interface class VenueCodeRepository {
  /// Fetches the code.
  Future<ApiResult<VenueCodeDto>> fetch();

  /// Makes a new code, so that the old one stops working.
  Future<ApiResult<VenueCodeDto>> renew();

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiVenueCodeRepository implements VenueCodeRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiVenueCodeRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<VenueCodeDto>> fetch() =>
      _api.call(getVenueCode, const EmptyPayload());

  @override
  Future<ApiResult<VenueCodeDto>> renew() =>
      _api.call(renewVenueCode, const EmptyPayload());

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps the code in memory. For tests and previews.
class FakeVenueCodeRepository implements VenueCodeRepository {
  /// Creates a fake that starts with [code].
  FakeVenueCodeRepository({String code = '7KQ4'}) : code = _dto(code);

  static VenueCodeDto _dto(String code) => VenueCodeDto(
    code: .fromJson(code),
    changedAt: DateTime.utc(2026, 6, 17, 18),
  );

  /// The code now.
  VenueCodeDto code;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the code was fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Somebody else makes the code [text].
  void changeElsewhere(String text) {
    code = _dto(text);
    say(
      LiveReceived(
        LiveEvent(
          type: venueCodeChangedEvent,
          eventId: '1',
          occurredAt: DateTime.now(),
        ),
      ),
    );
  }

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<VenueCodeDto>> _answer() async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final answer = code;
    await delay;
    return error == null ? Ok(answer) : Err(error);
  }

  @override
  Future<ApiResult<VenueCodeDto>> fetch() {
    fetches++;
    return _answer();
  }

  @override
  Future<ApiResult<VenueCodeDto>> renew() {
    if (errors.isEmpty) {
      code = VenueCodeDto(
        code: .random(other: code.code),
        changedAt: DateTime.now(),
      );
    }
    return _answer();
  }

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
