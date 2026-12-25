import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/trivia_cubit.dart';
import 'trivia_page.dart';
import 'trivia_parts.dart';
import 'trivia_strings.dart';

/// Opens the quiz.
///
/// Needs a [TriviaCubit] above the navigator. Takes no space while there is no
/// quiz.
class TriviaButton extends StatelessWidget {
  /// Creates the button in the language [languageCode].
  const TriviaButton({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final game = context.watch<TriviaCubit>().state.game;
    if (game == null) {
      return const SizedBox.shrink();
    }
    final strings = TriviaStrings.fromCode(languageCode);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: triviaControl(
        'button',
        (key) => FilledButton.icon(
          key: key,
          icon: const Icon(Icons.quiz_outlined),
          label: Text(
            game.phase == .finished ? strings.seeWinners : strings.playNow,
          ),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => TriviaPage(languageCode: languageCode),
            ),
          ),
        ),
      ),
    );
  }
}
