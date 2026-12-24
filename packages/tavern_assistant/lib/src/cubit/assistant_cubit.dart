import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/assistant_repository.dart';
import 'conversation.dart';

/// A conversation with the assistant.
@immutable
class AssistantState {
  /// Creates a state.
  const AssistantState({this.exchanges = const [], this.error});

  /// Oldest first. Only the last can be without an answer.
  final List<Exchange> exchanges;

  /// Why the last question has no answer, or `null`.
  final ApiError? error;

  /// Whether an answer is on its way.
  bool get isWaiting =>
      error == null && exchanges.isNotEmpty && exchanges.last.answer == null;

  @override
  bool operator ==(Object other) =>
      other is AssistantState &&
      other.error == error &&
      other.exchanges.length == exchanges.length &&
      Iterable<int>.generate(exchanges.length)
          .every((i) => other.exchanges[i] == exchanges[i]);

  @override
  int get hashCode => Object.hash(Object.hashAll(exchanges), error);
}

/// Keeps a conversation with the assistant. The server remembers none.
class AssistantCubit extends Cubit<AssistantState> {
  /// Creates a cubit without a conversation.
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  AssistantCubit(
    this._repository, {
    required this.onRefused,
    this._now = DateTime.now,
  }) : super(const AssistantState());

  final AssistantRepository _repository;
  final DateTime Function() _now;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// Changes with every new conversation, so that an answer to an old one does
  /// not get into it.
  Object _conversation = Object();

  /// The stock with a delivery that is on its way, or that nobody knows about.
  /// Also from before this conversation: another one could count twice.
  final Set<String> _uncertainStock = {};

  /// Asks [text], unless it is empty or too long, or an answer is on its way. A
  /// question that got no answer is replaced.
  Future<void> ask(String text) async {
    final question = normalizeAssistantQuestion(text);
    if (question == null || state.isWaiting) {
      return;
    }
    await _send([
      for (final exchange in state.exchanges)
        if (exchange.answer != null) exchange,
      Exchange(question),
    ]);
  }

  /// Asks the last question again, if it got no answer.
  Future<void> retry() async {
    if (state.error != null) {
      await _send(state.exchanges);
    }
  }

  Future<void> _send(List<Exchange> exchanges) async {
    emit(AssistantState(exchanges: List.unmodifiable(exchanges)));
    final conversation = _conversation;
    final result = await _repository.ask(
      AskAssistantRequest(
        messagesFor(exchanges),
        clock: LocalClockDto.ofDevice(_now()),
      ),
    );
    _reportRefusal(result);
    if (isClosed || conversation != _conversation) {
      return;
    }
    // Not `exchanges`: the person may have decided about an earlier change.
    final now = state.exchanges;
    emit(switch (result) {
      Ok(:final value) => AssistantState(
        exchanges: List.unmodifiable([
          ...now.take(now.length - 1),
          Exchange(
            now.last.question,
            answer: value.text,
            changes: List.unmodifiable([
              for (final proposal in value.proposals)
                SuggestedChange(
                  proposal,
                  status: switch (proposal) {
                    DeliveryProposalDto(:final stockId)
                        when _uncertainStock.contains(stockId) =>
                      .held,
                    _ => .open,
                  },
                ),
            ]),
          ),
        ]),
      ),
      Err(:final error) => AssistantState(exchanges: now, error: error),
    });
  }

  /// Makes the change at [index] of the exchange at [exchange], because the
  /// person confirmed it. Does nothing if it is already made or on its way.
  Future<void> confirm(int exchange, int index) async {
    final change = state.exchanges[exchange].changes[index];
    if (!change.canConfirm) {
      return;
    }
    final conversation = _conversation;
    void show(ChangeStatus status, [ApiError? error]) {
      if (!isClosed && conversation == _conversation) {
        _set(
          exchange,
          index,
          SuggestedChange(change.proposal, status: status, error: error),
        );
      }
    }

    // To say twice that something is sold out does no harm.
    final stockId = switch (change.proposal) {
      DeliveryProposalDto(:final stockId) => stockId,
      AvailabilityProposalDto() => null,
    };
    if (stockId != null && !_uncertainStock.add(stockId)) {
      return show(.held);
    }
    show(.sending);
    final result = await _repository.carryOut(change.proposal);
    _reportRefusal(result);
    final error = result.errorOrNull;
    if (stockId != null && error != null && !isDefiniteRefusal(error)) {
      return show(.unclear);
    }
    _uncertainStock.remove(stockId);
    show(error == null ? .done : .failed, error);
  }

  /// Notes that the person does not want a change. It can still be confirmed
  /// by asking again.
  void dismiss(int exchange, int index) {
    final change = state.exchanges[exchange].changes[index];
    if (change.canConfirm) {
      _set(
        exchange,
        index,
        SuggestedChange(change.proposal, status: .dismissed),
      );
    }
  }

  /// Whether nothing would be lost with [startAgain].
  bool get canStartAgain =>
      state.exchanges.isNotEmpty &&
      !state.exchanges
          .expand((exchange) => exchange.changes)
          .any((change) => change.status == .sending);

  /// Forgets everything, and starts a new conversation. Not while a change is on
  /// its way, or nobody would learn how that went.
  void startAgain() {
    if (!canStartAgain) {
      return;
    }
    _conversation = Object();
    emit(const AssistantState());
  }

  void _set(int exchange, int index, SuggestedChange change) => emit(
    AssistantState(
      error: state.error,
      exchanges: List.unmodifiable(
        [...state.exchanges]
          ..[exchange] = state.exchanges[exchange].withChange(index, change),
      ),
    ),
  );

  void _reportRefusal(ApiResult<Object?> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused(); // Also after the person has left this section.
    }
  }
}
