import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'trivia_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget triviaControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_trivia_$id',
  child: build(ValueKey('tavern_trivia_$id')),
);

/// How much time is left for [question], and [child] below it, which knows
/// whether time is up.
class TimeLeft extends StatelessWidget {
  /// Creates a view. Give it another key for each question.
  const TimeLeft({
    required this.question,
    required this.strings,
    required this.child,
    super.key,
    this.style,
  });

  /// The question.
  final AskedQuestionDto question;

  /// The texts.
  final TriviaStrings strings;

  /// Draws what depends on the time.
  final Widget Function({required bool isUp}) child;

  /// Of the seconds.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Countdown(
    left: question.left,
    builder: (context, left) => Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: left.inMilliseconds / question.limit.inMilliseconds,
            minHeight: 12,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        Text(
          left == .zero
              ? strings.timeIsUp
              : strings.seconds((left.inMilliseconds / 1000).ceil()),
          key: const ValueKey('tavern_trivia_left'),
          textAlign: .center,
          style: style ?? Theme.of(context).textTheme.titleMedium,
        ),
        child(isUp: left == .zero),
      ],
    ),
  );
}

/// How the best tables are doing.
class ScoreTable extends StatelessWidget {
  /// Creates a table with a [title].
  const ScoreTable({
    required this.title,
    required this.scores,
    required this.strings,
    super.key,
    this.mine,
  });

  /// What the scores are of.
  final String title;

  /// The best tables first.
  final List<TriviaScoreDto> scores;

  /// The texts.
  final TriviaStrings strings;

  /// The guest's own table, which stands out.
  final TriviaScoreDto? mine;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: textTheme.titleLarge),
        ),
        const SizedBox(height: 8),
        // So that the color of a row scrolls with it.
        Material(
          type: .transparency,
          child: Column(
            children: [
              for (final score in scores)
                ListTile(
                  leading: Text(
                    '${score.place}.',
                    style: textTheme.titleMedium,
                  ),
                  title: Text(strings.table(score.table)),
                  trailing: Text(
                    strings.points(score.points),
                    style: textTheme.titleMedium,
                  ),
                  selected: score == mine,
                  selectedColor: colorScheme.onSecondaryContainer,
                  selectedTileColor: colorScheme.secondaryContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
