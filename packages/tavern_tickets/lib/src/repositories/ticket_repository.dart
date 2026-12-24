import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What the bar and the kitchen do with tickets.
abstract interface class TicketRepository {
  /// Fetches what every station still has to make, oldest first.
  Future<ApiResult<TicketListDto>> fetch();

  /// Says that a station has made its part of an order.
  Future<ApiResult<void>> finish(String orderId, PrepStation station);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiTicketRepository implements TicketRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiTicketRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<TicketListDto>> fetch() =>
      _api.call(getOpenTickets, const EmptyPayload());

  @override
  Future<ApiResult<void>> finish(String orderId, PrepStation station) =>
      _api.call(finishTicket, FinishTicketRequest(orderId, station: station));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps tickets in memory. For tests and previews.
class FakeTicketRepository implements TicketRepository {
  /// Creates a fake with [tickets].
  FakeTicketRepository([this.tickets = const []]);

  /// The open tickets as they are now.
  List<TicketDto> tickets;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the tickets were fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Says that orders have changed, as the server does.
  void sayChanged() => say(
    LiveReceived(
      LiveEvent(
        type: ordersChangedEvent,
        eventId: '1',
        occurredAt: DateTime.now(),
      ),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final value = error == null ? run() : null;
    await delay;
    return error == null ? Ok(value as T) : Err(error);
  }

  @override
  Future<ApiResult<TicketListDto>> fetch() {
    fetches++;
    return _answer(() => TicketListDto(tickets));
  }

  @override
  Future<ApiResult<void>> finish(String orderId, PrepStation station) =>
      _answer<void>(() {
        tickets = [
          for (final ticket in tickets)
            if (ticket.orderId != orderId || ticket.station != station) ticket,
        ];
      });

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
