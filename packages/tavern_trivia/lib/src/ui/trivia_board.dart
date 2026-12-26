import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/trivia_cubit.dart';
import 'trivia_parts.dart';
import 'trivia_strings.dart';

/// The quiz on a big screen that everyone in the venue sees.
///
/// Needs a [TriviaCubit] without a table code above it.
class TriviaBoard extends StatefulWidget {
  /// Creates the board for the venue called [venueName].
  const TriviaBoard({
    required this.venueName,
    required this.languageCode,
    super.key,
  });

  /// Whose quiz it is.
  final String venueName;

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  State<TriviaBoard> createState() => _TriviaBoardState();
}

class _TriviaBoardState extends State<TriviaBoard> {
  late final TriviaCubit _trivia = context.read<TriviaCubit>();

  /// It is drawn for this size and then grows with the screen, so that a
  /// television shows large letters, whatever number of pixels it has.
  static const _size = Size(960, 540);

  @override
  void initState() {
    super.initState();
    _trivia.play();
  }

  @override
  void dispose() {
    _trivia.leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = TriviaStrings.fromCode(widget.languageCode);
    final state = context.watch<TriviaCubit>().state;
    final texts = context.texts;
    final game = state.game;
    return RealmPage(
      key: const ValueKey('tavern_trivia_board'),
      child: SizedBox.expand(
        child: FittedBox(
          child: SizedBox.fromSize(
            size: _size,
            child: MediaQuery.withNoTextScaling(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 24,
                  children: [
                    Row(
                      spacing: 24,
                      children: [
                        Expanded(
                          child: Text(
                            widget.venueName,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: texts.heading,
                          ),
                        ),
                        if (game?.question != null)
                          Text(
                            strings.progress(game!.number, game.count),
                            style: texts.name.copyWith(fontSize: 22),
                          ),
                      ],
                    ),
                    Expanded(child: _body(strings, texts, state)),
                    if (state.problem == .offline)
                      Text(
                        strings.offline,
                        style: texts.name.copyWith(fontSize: 22),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(TriviaStrings strings, RealmTexts texts, TriviaState state) =>
      switch (state.game) {
        TriviaGameDto(:final question?) && final game => _Question(
          key: ValueKey('${game.id} ${game.number}'),
          game: game,
          question: question,
          strings: strings,
        ),
        TriviaGameDto(phase: .finished) && final game => Column(
          crossAxisAlignment: .stretch,
          spacing: 24,
          children: [
            Text(
              strings.finalScores,
              style: texts.title.copyWith(fontSize: 46),
            ),
            Expanded(
              child: _Podium(scores: game.scores, strings: strings, count: 10),
            ),
          ],
        ),
        final game => Column(
          mainAxisAlignment: .center,
          spacing: 24,
          children: [
            Text(strings.quiz, style: texts.title.copyWith(fontSize: 56)),
            Text(
              game == null ? strings.soon : strings.scanToPlay,
              textAlign: .center,
              style: texts.title.copyWith(fontSize: 34),
            ),
            if (game != null)
              Text(
                strings.teams(game.teams),
                style: texts.name.copyWith(fontSize: 26),
              ),
          ],
        ),
      };
}

class _Question extends StatelessWidget {
  const _Question({
    required this.game,
    required this.question,
    required this.strings,
    super.key,
  });

  final TriviaGameDto game;
  final AskedQuestionDto question;
  final TriviaStrings strings;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 20,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, room) => Center(
              child: FittedBox(
                fit: .scaleDown,
                child: SizedBox(
                  width: room.maxWidth / _scaleFor(room.biggest, texts),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: _gap,
                    children: [
                      Text(
                        question.text.resolve(strings.name),
                        style: _questionStyle(texts),
                      ),
                      const SizedBox.shrink(),
                      for (var i = 0; i < question.answers.length; i += 2)
                        _pair(context, i),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (game.phase == .question)
          TimeLeft(
            question: question,
            strings: strings,
            style: texts.name.copyWith(fontSize: 26),
            child: ({required isUp}) => Text(
              strings.answeredBy(game.answered, game.teams),
              textAlign: .center,
              style: texts.name.copyWith(fontSize: 22),
            ),
          )
        else
          SizedBox(
            height: 88,
            child: _Podium(scores: game.scores, strings: strings, count: 4),
          ),
      ],
    );
  }

  // People read these from far away, so no calligraphy.
  static TextStyle _questionStyle(RealmTexts texts) =>
      texts.name.copyWith(fontSize: 38, height: 1.2);
  static TextStyle _answerStyle(RealmTexts texts) =>
      texts.name.copyWith(fontSize: 26, height: 1.2);

  static const _gap = 20.0;
  static const _padding = 20.0;

  /// How much smaller the texts have to get to fit into [room]. They then have
  /// more letters in a line, so that they use its whole width.
  double _scaleFor(Size room, RealmTexts texts) {
    for (var percent = 100; percent > 30; percent -= 5) {
      final scale = percent / 100;
      if (_heightAt(room.width / scale, texts) * scale <= room.height) {
        return scale;
      }
    }
    return 0.3;
  }

  double _heightAt(double width, RealmTexts texts) {
    double lines(LocalizedText text, TextStyle? style, double width) {
      final painter = TextPainter(
        text: TextSpan(text: text.resolve(strings.name), style: style),
        textDirection: .ltr,
      )..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    // Next to an answer is how many chose it, and whether it is right.
    final answerWidth = (width - _gap) / 2 - 2 * _padding - 100;
    final answers = [
      for (final answer in question.answers)
        lines(answer, _answerStyle(texts), answerWidth) + 2 * _padding,
    ];
    return lines(question.text, _questionStyle(texts), width) +
        _gap +
        [
          for (var i = 0; i < answers.length; i += 2)
            _gap + answers.skip(i).take(2).reduce(max),
        ].reduce((a, b) => a + b);
  }

  /// The answers at [first] and after it, side by side and as tall.
  Widget _pair(BuildContext context, int first) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: .stretch,
      spacing: _gap,
      children: [
        for (final index in [first, first + 1])
          Expanded(
            child: index < question.answers.length
                ? _answer(context, index)
                : const SizedBox.shrink(),
          ),
      ],
    ),
  );

  Widget _answer(BuildContext context, int index) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final isRight = index == question.correct;
    final foreground = isRight ? colors.onBrand : colors.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isRight ? colors.brand : colors.raised,
        borderRadius: Leaf.card,
      ),
      child: Padding(
        padding: const EdgeInsets.all(_padding),
        child: Row(
          spacing: 16,
          children: [
            Expanded(
              child: Text(
                question.answers[index].resolve(strings.name),
                style: _answerStyle(texts).copyWith(color: foreground),
              ),
            ),
            if (question.picks.elementAtOrNull(index) case final picks?)
              Text(
                '$picks',
                semanticsLabel: strings.chosenBy(picks),
                style: _answerStyle(texts).copyWith(color: foreground),
              ),
            if (isRight)
              Icon(
                RealmIcons.checkCircleFilled,
                size: 32,
                color: foreground,
                semanticLabel: strings.rightAnswer,
              ),
          ],
        ),
      ),
    );
  }
}

/// The best tables in two columns.
class _Podium extends StatelessWidget {
  const _Podium({
    required this.scores,
    required this.strings,
    required this.count,
  });

  final List<TriviaScoreDto> scores;
  final TriviaStrings strings;

  /// How many fit.
  final int count;

  @override
  Widget build(BuildContext context) {
    final style = context.texts.name.copyWith(fontSize: 22);
    final shown = scores.take(count);
    return Row(
      crossAxisAlignment: .start,
      spacing: 48,
      children: [
        for (final column in [shown.take(count ~/ 2), shown.skip(count ~/ 2)])
          Expanded(
            child: Column(
              spacing: 12,
              children: [
                for (final score in column)
                  Row(
                    spacing: 16,
                    children: [
                      Text('${score.place}.', style: style),
                      Expanded(
                        child: Text(
                          strings.table(score.table),
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: style,
                        ),
                      ),
                      Text(strings.points(score.points), style: style),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
