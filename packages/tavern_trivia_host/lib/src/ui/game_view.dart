import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/trivia_host_cubit.dart';
import 'trivia_host_controls.dart';
import 'trivia_host_screen.dart' show runStep;
import 'trivia_host_strings.dart';

/// The quiz that is on, with what the host can do next.
class GameView extends StatelessWidget {
  /// Creates a view. It needs a [TriviaHostCubit] above it.
  const GameView({required this.game, required this.isBusy, super.key});

  /// The quiz.
  final TriviaGameDto game;

  /// Whether the last step is still on its way.
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    final question = game.question;
    final isLast = game.number == game.count;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          // Not a lazy list, or the countdown starts again when it scrolls back
          // into view.
          child: SingleChildScrollView(
            // Each question starts at the top.
            key: ValueKey('${game.id} ${game.number}'),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                Wrap(
                  alignment: .spaceBetween,
                  crossAxisAlignment: .center,
                  spacing: 16,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        question == null
                            ? strings.quiz
                            : strings.progress(game.number, game.count),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    triviaControl(
                      'end_button',
                      (key) => TextButton(
                        key: key,
                        onPressed: isBusy ? null : () => _end(context, strings),
                        child: Text(strings.end),
                      ),
                    ),
                  ],
                ),
                if (question == null)
                  Text(strings.lobby)
                else
                  _QuestionView(game: game, question: question),
                const SizedBox(height: 24),
                if (game.scores.isEmpty)
                  Text(strings.noTeams)
                else
                  ScoreList(
                    title: game.phase == .lobby
                        ? strings.teams(game.teams)
                        : strings.scores,
                    scores: game.scores,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        triviaControl(
          'advance_button',
          (key) => FilledButton(
            key: key,
            onPressed: isBusy
                ? null
                : () => runStep(context, (host) => host.advance(game)),
            child: Text(switch (game.phase) {
              _ when isBusy => strings.loading,
              .lobby => strings.firstQuestion,
              .question => strings.showAnswer,
              .reveal ||
              .finished => isLast ? strings.showWinners : strings.nextQuestion,
            }),
          ),
        ),
      ],
    );
  }

  Future<void> _end(BuildContext context, TriviaHostStrings strings) async {
    final isSure = await confirm(
      context,
      title: strings.end,
      text: strings.endQuestion,
      action: strings.end,
    );
    if (isSure && context.mounted) {
      await runStep(context, (host) => host.end(game));
    }
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({required this.game, required this.question});

  final TriviaGameDto game;
  final AskedQuestionDto question;

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    final texts = Theme.of(context).textTheme;
    final isOpen = game.phase == .question;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 8),
        Text(question.text.resolve(strings.name), style: texts.titleLarge),
        const SizedBox(height: 16),
        if (isOpen) ...[
          Countdown(
            left: question.left,
            builder: (context, left) => Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: left.inMilliseconds / question.limit.inMilliseconds,
                    minHeight: 8,
                  ),
                ),
                Text(
                  left == .zero
                      ? strings.timeIsUp
                      : strings.seconds((left.inMilliseconds / 1000).ceil()),
                  key: const ValueKey('tavern_trivia_host_left'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(strings.answered(game.answered, game.teams)),
        for (final (index, answer) in question.answers.indexed)
          ListTile(
            key: ValueKey('tavern_trivia_host_answer_$index'),
            contentPadding: EdgeInsets.zero,
            leading: index == question.correct
                ? Icon(
                    Icons.check_circle,
                    color: Theme.of(context).colorScheme.primary,
                    semanticLabel: strings.rightAnswer,
                  )
                : const Icon(Icons.circle_outlined),
            title: Text(answer.resolve(strings.name)),
            // Not before, or whoever looks over a shoulder sees the favorite.
            trailing: isOpen
                ? null
                : Text(
                    strings.teams(question.picks.elementAtOrNull(index) ?? 0),
                  ),
          ),
        if (isOpen) Text(strings.onlyYou, style: texts.bodySmall),
      ],
    );
  }
}

/// How the tables are doing.
class ScoreList extends StatelessWidget {
  /// Creates a list with a [title].
  const ScoreList({required this.title, required this.scores, super.key});

  /// What the scores are of.
  final String title;

  /// The best tables first.
  final List<TriviaScoreDto> scores;

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final score in scores)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Text('${score.place}.'),
            title: Text(strings.table(score.table)),
            trailing: Text(strings.points(score.points)),
          ),
      ],
    );
  }
}
