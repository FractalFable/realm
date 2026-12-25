import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/trivia_cubit.dart';
import 'trivia_parts.dart';
import 'trivia_strings.dart';

/// The quiz on a guest's phone. Opening it takes the table into the quiz.
///
/// Needs a [TriviaCubit] above the navigator.
class TriviaPage extends StatefulWidget {
  /// Creates the page in the language [languageCode].
  const TriviaPage({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  State<TriviaPage> createState() => _TriviaPageState();
}

class _TriviaPageState extends State<TriviaPage> {
  late final TriviaCubit _trivia = context.read<TriviaCubit>();

  late final AppLifecycleListener _app;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _setPlaying(true);
    // Nobody plays while the phone is in a pocket.
    _app = AppLifecycleListener(
      onHide: () => _setPlaying(false),
      onShow: () => _setPlaying(true),
    );
  }

  @override
  void dispose() {
    _app.dispose();
    _setPlaying(false);
    super.dispose();
  }

  void _setPlaying(bool isPlaying) {
    if (isPlaying != _isPlaying) {
      _isPlaying = isPlaying;
      isPlaying ? _trivia.play() : _trivia.leave();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = TriviaStrings.fromCode(widget.languageCode);
    final state = context.watch<TriviaCubit>().state;
    final problem = switch (state.problem) {
      null => null,
      .offline => strings.offline,
      .unknownTable => strings.unknownTable,
      .notSent => strings.notSent,
      .tooLate => strings.tooLate,
    };
    return Scaffold(
      key: const ValueKey('tavern_trivia_page'),
      appBar: AppBar(
        leading: triviaControl(
          'back_button',
          (key) => IconButton(
            key: key,
            tooltip: strings.back,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
        title: Text(strings.quiz),
      ),
      body: SafeArea(
        // At the top, so that nothing moves when the answer is shown.
        child: Align(
          alignment: .topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            // Not a lazy list, or the countdown starts again when it scrolls
            // back into view.
            child: SingleChildScrollView(
              // Each question starts at the top.
              key: ValueKey('${state.game?.id} ${state.game?.number}'),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  if (problem != null) _Problem(problem),
                  if (state.quiz == null)
                    if (problem == null)
                      Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: strings.loading,
                        ),
                      )
                    else
                      const SizedBox.shrink()
                  else
                    ..._body(context, strings, state),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    TriviaStrings strings,
    TriviaState state,
  ) {
    final texts = Theme.of(context).textTheme;
    final game = state.game;
    final score = game?.mine?.score;
    return switch (game) {
      null => [Text(strings.noQuiz, textAlign: .center)],
      TriviaGameDto(phase: .lobby) => [
        if (game.mine != null)
          Text(
            strings.youAreIn,
            textAlign: .center,
            style: texts.headlineMedium,
          ),
        Text(strings.teams(game.teams), textAlign: .center),
        Text(strings.lobby, textAlign: .center),
      ],
      TriviaGameDto(phase: .finished) => [
        if (score != null)
          Text(
            score.place == 1 && score.points > 0
                ? strings.winner
                : strings.place(score),
            textAlign: .center,
            style: texts.headlineMedium,
          ),
        ScoreTable(
          title: strings.finalScores,
          scores: game.scores,
          strings: strings,
          mine: score,
        ),
      ],
      TriviaGameDto(:final question?) => [
        Text(strings.progress(game.number, game.count)),
        Semantics(
          header: true,
          liveRegion: true, // It comes by itself, and time is short.
          child: Text(
            question.text.resolve(strings.name),
            style: texts.headlineSmall,
          ),
        ),
        if (game.phase == .question)
          TimeLeft(
            question: question,
            strings: strings,
            child: ({required isUp}) => _Choices(
              question: question,
              strings: strings,
              chosen: game.mine?.answer ?? state.sending,
              hasAnswered: game.mine?.answer != null,
              onChosen: isUp || state.problem == .unknownTable
                  ? null
                  : _trivia.answer,
            ),
          )
        else
          ..._result(strings, texts, game, question),
      ],
      _ => const [],
    };
  }

  List<Widget> _result(
    TriviaStrings strings,
    TextTheme texts,
    TriviaGameDto game,
    AskedQuestionDto question,
  ) {
    final mine = game.mine;
    final score = mine?.score;
    return [
      if (mine != null)
        Semantics(
          liveRegion: true,
          child: Text(
            mine.answer == null
                ? strings.noAnswer
                : mine.answer == question.correct
                ? strings.right(mine.points ?? 0)
                : strings.wrong,
            textAlign: .center,
            style: texts.headlineSmall,
          ),
        ),
      _Choices(
        question: question,
        strings: strings,
        chosen: mine?.answer,
        hasAnswered: true,
        onChosen: null,
      ),
      if (score != null) Text(strings.place(score), textAlign: .center),
      ScoreTable(
        title: strings.scores,
        scores: game.scores,
        strings: strings,
        mine: score,
      ),
    ];
  }
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Card(
        key: const ValueKey('tavern_trivia_problem'),
        margin: EdgeInsets.zero,
        color: colors.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(text, style: TextStyle(color: colors.onErrorContainer)),
        ),
      ),
    );
  }
}

/// The answers, one below the other. Once the right one is known, it stands
/// out.
class _Choices extends StatelessWidget {
  const _Choices({
    required this.question,
    required this.strings,
    required this.chosen,
    required this.hasAnswered,
    required this.onChosen,
  });

  final AskedQuestionDto question;
  final TriviaStrings strings;

  /// What the table has chosen, if anything.
  final int? chosen;

  /// Whether the server has the answer.
  final bool hasAnswered;

  /// Or `null` if nobody can choose any more.
  final ValueChanged<int>? onChosen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 12,
    children: [
      for (final (index, answer) in question.answers.indexed)
        triviaControl(
          'answer_$index',
          (key) => _choice(context, key, index, answer.resolve(strings.name)),
        ),
      if (question.correct == null && onChosen != null)
        Semantics(
          liveRegion: true,
          child: Text(
            hasAnswered ? strings.answered : strings.chooseFast,
            textAlign: .center,
          ),
        ),
    ],
  );

  Widget _choice(BuildContext context, Key key, int index, String text) {
    final colors = Theme.of(context).colorScheme;
    final isRight = index == question.correct;
    final isChosen = index == chosen;
    final (background, foreground) = isRight
        ? (colors.primary, colors.onPrimary)
        : isChosen
        ? (colors.secondaryContainer, colors.onSecondaryContainer)
        : (colors.surfaceContainerHigh, colors.onSurface);
    return FilledButton(
      key: key,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        // What is chosen, or right, stays readable.
        disabledBackgroundColor: background,
        disabledForegroundColor: foreground,
        minimumSize: const Size.fromHeight(64),
        padding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: chosen != null || onChosen == null
          ? null
          : () => onChosen!(index),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 18))),
          if (isRight)
            Icon(Icons.check_circle, semanticLabel: strings.rightAnswer),
          if (isChosen)
            Icon(Icons.person_pin, semanticLabel: strings.yourAnswer),
        ],
      ),
    );
  }
}
