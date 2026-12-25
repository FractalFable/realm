import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';

/// The quiz, for everyone who can host it. Admins also write its questions.
class TriviaHosting extends StatelessWidget {
  /// Creates the section. It needs a [TriviaHostRepository] and a
  /// [TriviaQuestionRepository] above it.
  const TriviaHosting({required this.isAdmin, super.key});

  /// Whether this person can change the questions.
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    void onRefused() => unawaited(sessions.refresh());
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => TriviaHostCubit(
            context.read<TriviaHostRepository>(),
            onRefused: onRefused,
          )..listen(),
        ),
        BlocProvider(
          create: (context) {
            final questions = TriviaQuestionsCubit(
              context.read<TriviaQuestionRepository>(),
              onRefused: onRefused,
            );
            unawaited(questions.load());
            return questions;
          },
        ),
      ],
      child: TriviaHostScreen(
        canEditQuestions: isAdmin,
        // The guest app shows it, at the same origin.
        board: Uri.base.resolve('/quiz'),
      ),
    );
  }
}
