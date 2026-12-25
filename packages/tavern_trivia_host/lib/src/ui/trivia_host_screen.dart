import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/trivia_host_cubit.dart';
import '../cubit/trivia_questions_cubit.dart';
import 'game_view.dart';
import 'questions_screen.dart';
import 'trivia_host_controls.dart';
import 'trivia_host_strings.dart';

/// Where staff host a quiz, and admins write its questions.
///
/// Needs a [TriviaHostCubit] and a [TriviaQuestionsCubit] above it.
class TriviaHostScreen extends StatefulWidget {
  /// Creates the screen.
  const TriviaHostScreen({
    required this.canEditQuestions,
    required this.board,
    super.key,
  });

  /// Whether this person is an admin.
  final bool canEditQuestions;

  /// Where the big screen for a television is.
  final Uri board;

  @override
  State<TriviaHostScreen> createState() => _TriviaHostScreenState();
}

class _TriviaHostScreenState extends State<TriviaHostScreen> {
  bool _isEditing = false;

  @override
  Widget build(BuildContext context) {
    if (_isEditing && widget.canEditQuestions) {
      return QuestionsScreen(
        onClose: () {
          setState(() => _isEditing = false);
          // A quiz that began meanwhile has less time left by now, and others
          // can have changed the questions.
          unawaited(context.read<TriviaHostCubit>().refresh());
          unawaited(context.read<TriviaQuestionsCubit>().refresh());
        },
      );
    }
    final strings = TriviaHostStrings.of(context);
    final host = context.watch<TriviaHostCubit>();
    final state = host.state;
    final quiz = state.quiz;
    if (quiz == null) {
      return switch (state.error) {
        null => const TriviaLoading(),
        final error => TriviaFailure(
          text: strings.explain(error, conflict: strings.cannotStart),
          onRetry: host.refresh,
        ),
      };
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            if (state.error != null)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.outOfDate,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                  triviaControl(
                    'refresh_button',
                    (key) => TextButton(
                      key: key,
                      onPressed: host.refresh,
                      child: Text(strings.retry),
                    ),
                  ),
                ],
              ),
            Expanded(
              child: switch (state.game) {
                null => _StartView(
                  last: quiz.game,
                  board: widget.board,
                  onEditQuestions: widget.canEditQuestions
                      ? () => setState(() => _isEditing = true)
                      : null,
                ),
                final game => GameView(game: game, isBusy: state.isBusy),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a quiz, and shows who has won the last one.
class _StartView extends StatefulWidget {
  const _StartView({
    required this.last,
    required this.board,
    required this.onEditQuestions,
  });

  final TriviaGameDto? last;
  final Uri board;
  final VoidCallback? onEditQuestions;

  @override
  State<_StartView> createState() => _StartViewState();
}

class _StartViewState extends State<_StartView> {
  static const _counts = [5, 10, 15, 20, 25, 30, 40, maxTriviaRounds];

  int _count = 10;
  int _seconds = 20;

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    final titles = Theme.of(context).textTheme;
    final questions = context.watch<TriviaQuestionsCubit>();
    final last = widget.last;
    return ListView(
      children: [
        Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          children: [
            Semantics(
              header: true,
              child: Text(strings.quiz, style: titles.headlineSmall),
            ),
            if (widget.onEditQuestions case final onEdit?)
              triviaControl(
                'questions_button',
                (key) => TextButton.icon(
                  key: key,
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(strings.questions),
                  onPressed: onEdit,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        // First, because this is where the host lands when a quiz is over.
        if (last != null && last.scores.isNotEmpty) ...[
          ScoreList(title: strings.lastScores, scores: last.scores),
          const SizedBox(height: 32),
        ],
        Text(strings.intro),
        const SizedBox(height: 8),
        SelectableText(
          strings.onTelevision(
            widget.board.replace(queryParameters: {'lang': strings.name}),
          ),
        ),
        const SizedBox(height: 24),
        switch (questions.state) {
          TriviaQuestionsLoading() => const TriviaLoading(),
          TriviaQuestionsFailure(:final error) => TriviaFailure(
            text: strings.explain(error, conflict: strings.full),
            onRetry: questions.load,
          ),
          TriviaQuestionsReady(:final all) when all.questions.isEmpty =>
            TriviaFailure(
              text: strings.tooFewQuestions,
              onRetry: questions.load,
            ),
          TriviaQuestionsReady(:final all) => _form(
            strings,
            all.questions.length,
          ),
        },
      ],
    );
  }

  Widget _form(TriviaHostStrings strings, int available) {
    final counts = [
      for (final count in _counts)
        if (count <= available) count,
      // With few questions, a quiz can ask all of them.
      if (available < _counts.last && !_counts.contains(available)) available,
    ];
    final count = counts.lastWhere(
      (count) => count <= _count,
      orElse: () => counts.first,
    );
    final isBusy = context.watch<TriviaHostCubit>().state.isBusy;
    return Column(
      // The fields start over with other choices, or they keep one that is gone.
      key: ValueKey(available),
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        _choice('count', strings.questionCount, count, {
          for (final count in counts) count: '$count',
        }, (count) => _count = count),
        _choice('seconds', strings.timePerQuestion, _seconds, {
          for (final time in triviaSeconds) time: strings.seconds(time),
        }, (seconds) => _seconds = seconds),
        triviaControl(
          'open_button',
          (key) => FilledButton(
            key: key,
            onPressed: isBusy ? null : () => _open(count),
            child: Text(isBusy ? strings.loading : strings.open),
          ),
        ),
      ],
    );
  }

  Future<void> _open(int count) async {
    final questions = context.read<TriviaQuestionsCubit>();
    final isOpen = await runStep(
      context,
      (host) => host.start(count: count, seconds: _seconds),
    );
    if (!isOpen) {
      await questions.refresh(); // Someone may have deleted some.
    }
  }

  Widget _choice(
    String id,
    String label,
    int value,
    Map<int, String> choices,
    ValueChanged<int> onChosen,
  ) => triviaControl(
    '${id}_field',
    (key) => DropdownButtonFormField<int>(
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
      ),
      items: [
        for (final MapEntry(:key, :value) in choices.entries)
          DropdownMenuItem(value: key, child: Text(value)),
      ],
      onChanged: (chosen) => setState(() => onChosen(chosen!)),
    ),
  );
}

/// Lets the host take one [step]. Says why it failed, or returns `true`.
Future<bool> runStep(
  BuildContext context,
  Future<ApiError?> Function(TriviaHostCubit host) step,
) async {
  final strings = TriviaHostStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final error = await step(context.read<TriviaHostCubit>());
  // The app checks who is signed in after a refusal, and this screen goes.
  if (error != null && !isRefusal(error)) {
    say(messenger, strings.explain(error, conflict: strings.cannotStart));
  }
  return error == null;
}
