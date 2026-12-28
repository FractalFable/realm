import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/ai_choice.dart';
import '../repositories/ai_repository.dart';
import '../repositories/readable_notes.dart';
import '../services/note_answerer.dart';

/// Whether there is somebody to ask.
@immutable
sealed class const AssistantState();

/// This device is still looking which model the person chose.
final class const AssistantLoading() extends AssistantState;

/// The person has not chosen a model on this device.
final class const AssistantNotSetUp() extends AssistantState;

/// The person can ask.
final class const AssistantReady(
  final AiChoice choice, {

  /// Oldest first. Only the last can still be on its way.
  final List<Exchange> exchanges = const [],

  /// Whether this device forgets [choice] when the page closes.
  final bool isTemporary = false,
}) extends AssistantState {
  /// Whether an answer is on its way.
  bool get isWaiting => switch (exchanges.lastOrNull?.outcome) {
    Searching() || Reading() => true,
    _ => false,
  };
}

/// A conversation about the open notes. It is only in memory, and goes when the
/// notes are locked.
class AssistantCubit(
  final AiRepository _ai,
  final ReadableNotes _notes, {
  final DateTime Function() _now = DateTime.now,
}) extends Cubit<AssistantState> {
  this : super(const AssistantLoading());

  late final _answerer = NoteAnswerer(_ai);

  /// Ends the question that is on its way.
  Completer<void>? _asking;

  /// Goes up with each choice, so that a slow one does not replace a later one.
  int _choices = 0;

  /// Looks which model the person chose.
  Future<void> load() async {
    final before = _choices;
    final choice = await _ai.load();
    if (!isClosed && before == _choices) {
      emit(choice == null ? const AssistantNotSetUp() : AssistantReady(choice));
    }
  }

  /// The models that somebody with [access] can choose.
  Future<Result<List<String>, LlmProblem>> models(AiAccess access) =>
      _ai.models(access);

  /// Asks [choice] from now on.
  ///
  /// The conversation starts again: it can quote notes that the new model may
  /// not read.
  Future<void> choose(AiChoice choice) async {
    final change = ++_choices;
    _stop();
    emit(AssistantReady(choice));
    final isKept = await _ai.save(choice);
    if (state case AssistantReady(:final exchanges)
        when !isClosed && change == _choices && !isKept) {
      emit(AssistantReady(choice, exchanges: exchanges, isTemporary: true));
    }
  }

  /// Forgets the choice, its key, and the conversation.
  void forget() {
    _choices++;
    _stop();
    _ai.forget();
    emit(const AssistantNotSetUp());
  }

  /// Asks [text], unless it is empty or an answer is on its way. Returns whether
  /// it was asked. A question that got no answer is replaced.
  bool ask(String text) {
    final question = text.trim();
    final ready = state;
    if (ready is! AssistantReady || ready.isWaiting || question.isEmpty) {
      return false;
    }
    final earlier = [
      for (final exchange in ready.exchanges)
        if (exchange.outcome is! Failed) exchange,
    ];
    unawaited(_ask(question, earlier));
    return true;
  }

  /// Asks the last question again, if it failed.
  void retry() {
    if (state case AssistantReady(
      exchanges: [..., Exchange(:final question, outcome: Failed())],
    )) {
      ask(question);
    }
  }

  Future<void> _ask(String question, List<Exchange> earlier) async {
    final asking = _asking = Completer<void>();
    final answer = _answerer.answer(
      question,
      choice: (state as AssistantReady).choice,
      notes: () => _notes.notes,
      today: _now(),
      earlier: earlier,
      cancelled: asking.future,
    );
    await for (final outcome in answer) {
      // Not after it was cancelled, whatever came instead.
      if (isClosed || _asking != asking) {
        return;
      }
      _show([...earlier, Exchange(question, outcome)]);
    }
    if (_asking == asking) {
      _asking = null;
    }
  }

  /// Does not wait for the answer anymore. Returns the question, so that the
  /// person can change it.
  String? cancel() {
    if (state case AssistantReady(:final exchanges, isWaiting: true)) {
      _stop();
      _show(exchanges.take(exchanges.length - 1));
      return exchanges.last.question;
    }
    return null;
  }

  /// Forgets the conversation.
  void startAgain() {
    if (state is AssistantReady) {
      _stop();
      _show(const []);
    }
  }

  void _show(Iterable<Exchange> exchanges) {
    if (state case AssistantReady(:final choice, :final isTemporary)) {
      emit(
        AssistantReady(
          choice,
          exchanges: List.unmodifiable(exchanges),
          isTemporary: isTemporary,
        ),
      );
    }
  }

  void _stop() {
    _asking?.complete();
    _asking = null;
  }

  @override
  Future<void> close() {
    _stop();
    return super.close();
  }
}
