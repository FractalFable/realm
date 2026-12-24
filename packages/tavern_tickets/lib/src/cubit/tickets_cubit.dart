import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/ticket_repository.dart';

/// What a display shows.
@immutable
class TicketBoard {
  /// Creates a board. Without [tickets], it is still loading.
  TicketBoard({
    List<TicketDto>? tickets,
    this.isLive = false,
    this.error,
    Set<String> finishing = const {},
  }) : tickets = tickets == null ? null : List.unmodifiable(tickets),
       finishing = Set.unmodifiable(finishing);

  /// What this station has to make, oldest first, or `null` if it never
  /// arrived.
  final List<TicketDto>? tickets;

  /// Whether changes arrive at once. If not, the display asks now and then.
  final bool isLive;

  /// Why the last fetch failed. The [tickets] can then be out of date.
  final ApiError? error;

  /// The ids of the orders whose part somebody here is finishing right now.
  final Set<String> finishing;

  @override
  bool operator ==(Object other) =>
      other is TicketBoard &&
      other.isLive == isLive &&
      other.error == error &&
      listEquals(other.tickets, tickets) &&
      setEquals(other.finishing, finishing);

  @override
  int get hashCode => Object.hash(
    isLive,
    error,
    Object.hashAll(tickets ?? const []),
    Object.hashAllUnordered(finishing),
  );
}

/// Keeps the display of one station up to date, and finishes its tickets.
class TicketsCubit extends Cubit<TicketBoard> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onNewTicket] when tickets arrive while the display is open, and
  /// [onRefused] when the server says that this person may not do something.
  TicketsCubit(
    this._repository, {
    required this.station,
    required this.onNewTicket,
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(TicketBoard());

  final TicketRepository _repository;

  /// Whose display this is.
  final PrepStation station;

  /// Called when at least one new ticket has arrived.
  final void Function() onNewTicket;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;

  /// The orders that have been on the display, so that each one rings once.
  final Set<String> _seen = {};
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Fetches the tickets, and listens for changes until the cubit closes.
  void start() {
    unawaited(refresh());
    _setLive(false);
    _signals ??= _repository.listen().listen((signal) {
      switch (signal) {
        case LiveConnected():
          _setLive(true);
          unawaited(refresh());
        case LiveLost():
          _setLive(false);
        case LiveReceived(:final event):
          if (event.type == ordersChangedEvent) {
            unawaited(refresh());
          }
      }
    });
  }

  void _setLive(bool isLive) {
    if (isLive) {
      _poll?.cancel();
      _poll = null;
    } else {
      _poll ??= Timer.periodic(pollEvery, (_) => unawaited(refresh()));
    }
    _emit(isLive: isLive);
  }

  /// Fetches the tickets. If it is fetching already, it does so once more after
  /// that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch();
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      if (result.errorOrNull case final error?) {
        _checkRefused(error); // Also after the display has closed.
      }
      if (!isClosed) {
        _take(result);
      }
    }
    _fetching = null; // Here, so that no call falls between the two.
  }

  void _take(ApiResult<TicketListDto> result) {
    switch (result) {
      case Ok(:final value):
        final tickets = [
          for (final ticket in value.tickets)
            if (ticket.station == station) ticket,
        ];
        final isFirst = state.tickets == null;
        // No short cut: every ticket has to be noted.
        final arrived = [
          for (final ticket in tickets)
            if (_seen.add(ticket.orderId)) ticket,
        ];
        emit(
          TicketBoard(
            tickets: tickets,
            isLive: state.isLive,
            finishing: state.finishing,
          ),
        );
        if (!isFirst && arrived.isNotEmpty) {
          onNewTicket();
        }
      case Err(:final error):
        _emit(error: error);
    }
  }

  /// Finishes [ticket]. Returns why that failed, or `null`.
  Future<ApiError?> finish(TicketDto ticket) async {
    final id = ticket.orderId;
    if (state.finishing.contains(id)) {
      return null;
    }
    _emit(finishing: {...state.finishing, id});
    final result = await _repository.finish(id, station);
    final error = result.errorOrNull;
    if (error != null) {
      _checkRefused(error); // Also after the display has closed.
    }
    if (isClosed) {
      return null;
    }
    // Also after an error: a colleague may have been faster, or only the answer
    // got lost.
    await refresh();
    if (isClosed) {
      return null;
    }
    _emit(finishing: state.finishing.difference({id}));
    return error;
  }

  void _checkRefused(ApiError error) {
    if (error.code == .unauthorized || error.code == .forbidden) {
      onRefused();
    }
  }

  /// Changes a part of the state, and keeps the rest.
  void _emit({bool? isLive, ApiError? error, Set<String>? finishing}) => emit(
    TicketBoard(
      tickets: state.tickets,
      isLive: isLive ?? state.isLive,
      error: error ?? state.error,
      finishing: finishing ?? state.finishing,
    ),
  );

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}
