import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';

import '../sample_questions.dart';
import 'pump_host.dart';

void main() {
  late FakeTriviaQuestionRepository repository;
  late int closed;
  setUp(() {
    repository = sampleRepository();
    closed = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    final cubit = TriviaQuestionsCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await pumpScreen(
      tester,
      BlocProvider.value(
        value: cubit,
        child: QuestionsScreen(onClose: () => closed++),
      ),
      brightness: brightness,
      seed: seed,
      size: size,
    );
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String field, String text) =>
      tester.enterText(control('${field}_field'), text);

  testWidgets('shows, finds, and goes back', (tester) async {
    await pump(tester);
    expect(find.text('Search (2)'), findsOneWidget);
    expect(find.text('Eight'), findsOneWidget);
    await type(tester, 'search', ' ATLANTIC');
    await tester.pump();
    expect(control('open_legs'), findsNothing);
    expect(control('open_ocean'), findsOneWidget);
    await type(tester, 'search', 'river');
    await tester.pump();
    expect(find.text('No question has these words.'), findsOneWidget);
    await tap(tester, 'back_button');
    expect(closed, 1);
  });

  testWidgets('adds a question, and stays open on an error', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tap(tester, 'save_button');
    expect(
      find.text('Enter a question in at least one language.'),
      findsNWidgets(2),
    );
    expect(control('correct_error'), findsOneWidget);
    await type(tester, 'question_en', ' Is the sky blue? ');
    await type(tester, 'answer_0_en', 'Yes');
    await type(tester, 'answer_3_en', 'yes');
    await type(tester, 'answer_3_sl', 'Da');
    await tap(tester, 'save_button');
    expect(find.text('Enter an answer.'), findsOneWidget);
    expect(find.text('This answer is there twice.'), findsOneWidget);
    expect(find.text('The question is not in this language.'), findsOneWidget);
    await type(tester, 'answer_1_en', 'No');
    await type(tester, 'answer_3_en', 'Only at noon');
    await type(tester, 'answer_3_sl', '');
    // The third answer is empty, so it cannot be the right one.
    await tap(tester, 'correct_2');
    await tap(tester, 'save_button');
    expect(control('correct_error'), findsOneWidget);
    await tap(tester, 'correct_3');
    repository.errors.add(full);
    await tap(tester, 'save_button');
    expect(find.textContaining('no room for more'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(control('question_dialog'), findsNothing);
    expect(
      repository.questions.first,
      TriviaQuestionDto(
        id: 'new-1',
        text: LocalizedText(const {'en': 'Is the sky blue?'}),
        answers: [
          for (final answer in ['Yes', 'No', 'Only at noon'])
            LocalizedText({'en': answer}),
        ],
        correct: 2,
      ),
    );
  });

  testWidgets('changes a question', (tester) async {
    await pump(tester);
    await tap(tester, 'open_legs');
    await type(tester, 'answer_1_sl', '');
    await tap(tester, 'save_button');
    expect(find.text('Enter an answer.'), findsOneWidget);
    await type(tester, 'answer_1_sl', 'O' * 101);
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 100 characters.'), findsOneWidget);
    await type(tester, 'answer_1_sl', 'Osem nog');
    await tap(tester, 'save_button');
    expect(repository.questions.first.id, 'legs');
    expect(repository.questions.first.correct, 1);
    expect(repository.questions.first.answers[1].translations, {
      'en': 'Eight',
      'sl': 'Osem nog',
    });
  });

  testWidgets('takes a question in more languages', (tester) async {
    await pump(tester);
    await tap(tester, 'open_legs');
    expect(control('question_de_field'), findsNothing);
    await tap(tester, 'add_de');
    await type(tester, 'question_de', 'Wie viele Beine hat eine Spinne?');
    await type(tester, 'answer_0_de', 'Acht');
    await tap(tester, 'save_button');
    // Only the second answer lacks one, because the others are empty.
    expect(find.text('Enter an answer.'), findsOneWidget);
    await type(tester, 'answer_1_de', 'acht');
    await tap(tester, 'save_button');
    expect(find.text('This answer is there twice.'), findsOneWidget);
    await type(tester, 'answer_0_de', 'Sechs');
    await tap(tester, 'save_button');
    expect(control('question_dialog'), findsNothing);
    final TriviaQuestionDto(:text, :answers) = repository.questions.first;
    expect(text.resolve('de'), 'Wie viele Beine hat eine Spinne?');
    expect(areTriviaAnswers(answers, text), isTrue);
    expect(answers.map((answer) => answer.resolve('de')), ['Sechs', 'acht']);

    // The next one can stay without it.
    await tap(tester, 'open_ocean');
    expect(find.text('Question in German'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(control('question_dialog'), findsNothing);
    expect(repository.questions.last, ocean);
  });

  testWidgets('keeps a language that it does not show, if it can', (
    tester,
  ) async {
    LocalizedText both(String text) =>
        LocalizedText({'en': text, 'fr': '$text (fr)'});
    final french = TriviaQuestionDto(
      id: 'french',
      text: both('Which one is a color?'),
      answers: [both('Red'), both('Two'), both('Tuesday')],
      correct: 0,
    );
    repository.questions = [french];
    await pump(tester);
    await tap(tester, 'open_french');
    await tap(tester, 'save_button');
    expect(repository.questions.single, french);

    // An answer without any words that somebody sees is gone.
    await tap(tester, 'open_french');
    await type(tester, 'answer_2_en', '');
    await tap(tester, 'save_button');
    expect(control('question_dialog'), findsNothing);
    var saved = repository.questions.single;
    expect(saved.text, french.text);
    expect(saved.answers, french.answers.take(2));

    // The new answer has no French, so nobody could play in French.
    await tap(tester, 'open_french');
    await type(tester, 'answer_2_en', 'Loud');
    await tap(tester, 'save_button');
    expect(control('question_dialog'), findsNothing);
    saved = repository.questions.single;
    expect(saved.text.translations, {'en': 'Which one is a color?'});
    expect(saved.answers, hasLength(3));
    expect(areTriviaAnswers(saved.answers, saved.text), isTrue);
  });

  testWidgets('says which text the server would refuse', (tester) async {
    await pump(tester);
    await tap(tester, 'open_ocean');
    await type(tester, 'answer_0_en', 'Paci\u200Bfic');
    await tap(tester, 'save_button');
    expect(find.textContaining('nobody can see'), findsOneWidget);
    await type(tester, 'answer_0_en', '😀' * 100);
    await type(tester, 'question_en', 'Which ocean\nis the\tlargest?');
    await tap(tester, 'save_button');
    expect(repository.questions[1].text, ocean.text);
    expect(repository.questions[1].answers.first.resolve('en'), '😀' * 100);
  });

  testWidgets('keeps the search when the questions come back', (tester) async {
    await pump(tester);
    await type(tester, 'search', 'ocean');
    await tester.pump();
    repository.errors.addAll([null, offline]);
    await tap(tester, 'delete_ocean');
    await tap(tester, 'confirm_button');
    await tap(tester, 'retry_button');
    expect(find.text('ocean'), findsOneWidget);
    expect(find.text('No question has these words.'), findsOneWidget);
  });

  testWidgets('deletes a question only once', (tester) async {
    await pump(tester);
    final slow = Completer<void>();
    repository.delay = slow.future;
    await tap(tester, 'delete_legs');
    await tap(tester, 'confirm_button');
    expect(
      tester.widget<RealmIconButton>(control('delete_legs')).onPressed,
      isNull,
    );
    slow.complete();
    await tester.pumpAndSettle();
    expect(repository.questions, [ocean]);
  });

  testWidgets('deletes a question if the person is sure', (tester) async {
    await pump(tester);
    await tap(tester, 'delete_legs');
    await tap(tester, 'cancel_button');
    expect(repository.questions, hasLength(2));
    repository.errors.add(offline);
    await tap(tester, 'delete_legs');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'delete_legs');
    await tap(tester, 'confirm_button');
    expect(repository.questions, [ocean]);
  });

  testWidgets('closes the form when the person may no longer do it', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'open_ocean');
    repository.errors.add(forbidden);
    await tap(tester, 'save_button');
    expect(control('question_dialog'), findsNothing);
  });

  testWidgets('can retry, and speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository
      ..questions = []
      ..errors.add(offline);
    await pump(tester);
    expect(find.textContaining('ni dosegljiv'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.textContaining('Vprašanj še ni'), findsOneWidget);
  });

  for (final (brightness, seed, size) in looks) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await expectAccessible(tester);
      await tap(tester, 'open_ocean');
      await expectAccessible(tester);
      await type(tester, 'answer_0_en', '');
      await tap(tester, 'save_button'); // Shows two errors.
      await expectAccessible(tester);
      await tap(tester, 'cancel_button');
      await tap(tester, 'delete_ocean');
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
