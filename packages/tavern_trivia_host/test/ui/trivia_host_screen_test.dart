import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';

import '../sample_game.dart';
import '../sample_questions.dart';
import 'pump_host.dart';

void main() {
  late FakeTriviaHostRepository quiz;
  late FakeTriviaQuestionRepository questions;
  setUp(() {
    quiz = FakeTriviaHostRepository();
    questions = sampleRepository();
  });

  Future<TriviaHostCubit> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    final host = TriviaHostCubit(quiz, onRefused: () {});
    final all = TriviaQuestionsCubit(questions, onRefused: () {});
    addTearDown(host.close);
    addTearDown(all.close);
    unawaited(host.refresh());
    unawaited(all.load());
    await pumpScreen(
      tester,
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: host),
          BlocProvider.value(value: all),
        ],
        child: TriviaHostScreen(
          canEditQuestions: isAdmin,
          board: Uri.parse('https://example.com/quiz'),
        ),
      ),
      brightness: brightness,
      seed: seed,
      size: size,
    );
    await tester.pump();
    return host;
  }

  /// Taps without waiting for the countdown to end.
  Future<void> step(WidgetTester tester, String name) async {
    await tester.tap(control(name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('hosts a quiz from the start to the end', (tester) async {
    quiz.script.addAll([
      game(.lobby),
      game(.question),
      game(.reveal),
      game(.question, number: 2),
      game(.reveal, number: 2),
      game(.finished, number: 2),
    ]);
    await pump(tester);
    expect(
      find.textContaining('https://example.com/quiz?lang=en'),
      findsOneWidget,
    );
    await step(tester, 'open_button');
    expect((quiz.requests.single as StartTriviaRequest).toJson(), {
      'count': 2,
      'seconds': 20,
    });
    expect(find.text('Tables: 3'), findsOneWidget);
    expect(find.text('Table 4, Garden'), findsOneWidget);

    await tester.tap(control('advance_button'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Question 1 of 2'), findsOneWidget);
    expect(find.text('15 s'), findsOneWidget);
    expect(find.text('Answered: 2 of 3 tables'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Right answer')), findsOneWidget);
    expect(find.text('Tables: 1'), findsNothing);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('8 s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Time is up'), findsOneWidget);

    await step(tester, 'advance_button');
    expect(find.text('Tables: 1'), findsNWidgets(2));
    expect(find.text('Next question'), findsOneWidget);
    await step(tester, 'advance_button');
    expect(find.text('Question 2 of 2'), findsOneWidget);
    await step(tester, 'advance_button');
    expect(find.text('Show who has won'), findsOneWidget);
    await step(tester, 'advance_button');
    expect(find.text('The last quiz'), findsOneWidget);
    expect(find.text('180 pts'), findsOneWidget);
    expect(control('open_button'), findsOneWidget);
  });

  testWidgets('ends a quiz if the host is sure', (tester) async {
    quiz
      ..game = game(.reveal)
      ..script.add(null);
    await pump(tester);
    await tap(tester, 'end_button');
    await tap(tester, 'cancel_button');
    expect(quiz.requests, isEmpty);
    await tap(tester, 'end_button');
    await tap(tester, 'confirm_button');
    expect(quiz.requests, ['g1']);
    expect(control('open_button'), findsOneWidget);
  });

  testWidgets('offers as many questions as there are', (tester) async {
    questions.questions = [
      for (var i = 0; i < 12; i++)
        TriviaQuestionDto(
          id: 'q$i',
          text: legs.text,
          answers: legs.answers,
          correct: 0,
        ),
    ];
    quiz.script.add(game(.lobby));
    await pump(tester);
    await tap(tester, 'count_field');
    expect(find.text('5'), findsOneWidget);
    expect(find.text('15'), findsNothing);
    await tester.tap(find.text('12').last);
    await tester.pumpAndSettle();
    await tap(tester, 'seconds_field');
    await tester.tap(find.text('60 s').last);
    await tester.pumpAndSettle();
    await tap(tester, 'open_button');
    expect((quiz.requests.single as StartTriviaRequest).toJson(), {
      'count': 12,
      'seconds': 60,
    });
  });

  testWidgets('only admins get to the questions', (tester) async {
    questions.questions = [];
    await pump(tester, isAdmin: false);
    expect(control('questions_button'), findsNothing);
    expect(control('open_button'), findsNothing);
    expect(find.textContaining('needs questions first'), findsOneWidget);
  });

  testWidgets('knows how many are left after deleting some', (tester) async {
    quiz.script.add(game(.lobby));
    await pump(tester);
    await tap(tester, 'questions_button');
    await tap(tester, 'delete_legs');
    await tap(tester, 'confirm_button');
    await tap(tester, 'back_button');
    await tap(tester, 'open_button');
    expect((quiz.requests.single as StartTriviaRequest).count, 1);
  });

  testWidgets('sees what others did to the questions', (tester) async {
    final all = [
      for (var i = 0; i < 12; i++)
        TriviaQuestionDto(
          id: 'q$i',
          text: legs.text,
          answers: legs.answers,
          correct: 0,
        ),
    ];
    questions.questions = [];
    await pump(tester);
    questions.questions = all;
    await tap(tester, 'retry_button');
    expect(find.text('10'), findsOneWidget);

    questions.questions = all.sublist(0, 3);
    quiz.errors.add(full);
    await tap(tester, 'open_button');
    expect(find.textContaining('a quiz already'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tap(tester, 'questions_button');
    questions.questions = all.sublist(0, 5);
    await tap(tester, 'back_button');
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('shows who has won first, also on a tiny phone', (tester) async {
    quiz.game = game(.finished);
    await pump(tester, size: const Size(320, 568));
    expect(find.text('Table 4, Garden').hitTestable(), findsOneWidget);
  });

  testWidgets('says what went wrong, and what is out of date', (tester) async {
    quiz.errors.add(offline);
    final host = await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    quiz.errors.add(full);
    await tap(tester, 'open_button');
    expect(find.textContaining('a quiz already'), findsOneWidget);
    quiz.errors.add(offline);
    unawaited(host.refresh());
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('out of date'), findsOneWidget);
    expect(control('open_button'), findsOneWidget);
    await tap(tester, 'refresh_button');
    expect(find.textContaining('out of date'), findsNothing);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    quiz.game = game(.reveal);
    await pump(tester);
    expect(find.text('Koliko nog ima pajek?'), findsOneWidget);
    expect(find.text('Osem'), findsOneWidget);
    expect(find.text('Miza 4, Garden'), findsOneWidget);
  });

  for (final (brightness, seed, size) in looks) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      quiz.script.addAll([game(.lobby), game(.question), game(.reveal)]);
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await expectAccessible(tester);
      await tap(tester, 'open_button');
      await expectAccessible(tester);
      await step(tester, 'advance_button');
      await expectAccessible(tester);
      await step(tester, 'advance_button');
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
