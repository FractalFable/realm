import 'package:flutter/widgets.dart';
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
          child: RealmProgressBar(
            value: left.inMilliseconds / question.limit.inMilliseconds,
            height: 12, // Also seen from far away, on the big screen.
          ),
        ),
        Text(
          left == .zero
              ? strings.timeIsUp
              : strings.seconds((left.inMilliseconds / 1000).ceil()),
          key: const ValueKey('tavern_trivia_left'),
          textAlign: .center,
          style: style ?? context.texts.name,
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
    final texts = context.texts;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Semantics(header: true, child: Text(title, style: texts.heading)),
        const SizedBox(height: 8),
        Column(
          children: [
            for (final score in scores)
              RealmTile(
                leading: Text('${score.place}.', style: texts.name),
                title: Text(strings.table(score.table)),
                trailing: Text(strings.points(score.points), style: texts.name),
                selected: score == mine,
              ),
          ],
        ),
      ],
    );
  }
}
