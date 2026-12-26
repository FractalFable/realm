import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_trivia/tavern_trivia.dart';

import '../sample_trivia.dart';

void main() {
  late FakeTriviaRepository repository;
  setUp(() => repository = FakeTriviaRepository());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .dark,
    int seed = 0xFF6B2D5C,
    Size size = const Size(1920, 1080),
    String language = 'en',
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => TriviaCubit(repository, code: null),
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: TriviaBoard(venueName: 'Example Venue', languageCode: language),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> show(WidgetTester tester, TriviaGameDto? game) async {
    repository.game = game;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  testWidgets('follows a quiz without joining it', (tester) async {
    await pump(tester);
    expect(find.text('The quiz starts soon.'), findsOneWidget);
    await show(tester, game(.lobby));
    expect(find.textContaining('Scan the code'), findsOneWidget);
    await show(tester, game(.question));
    expect(find.text('Question 1 of 2'), findsOneWidget);
    expect(find.text('Answered: 1 of 3 tables'), findsOneWidget);
    expect(find.byIcon(RealmIcons.checkCircleFilled), findsNothing);
    await show(tester, game(.reveal));
    expect(find.byIcon(RealmIcons.checkCircleFilled), findsOneWidget);
    expect(find.text('180 pts'), findsOneWidget);
    await show(tester, game(.finished));
    expect(find.text('Final scores'), findsOneWidget);
    repository.errors.add(offline);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('We keep trying'), findsOneWidget);
    expect(repository.joins, isEmpty);
  });

  testWidgets('has room for the longest texts and many tables', (tester) async {
    String words(int length) => ('word ' * 100).substring(0, length - 1).trim();
    final many = [
      for (var i = 1; i <= 10; i++)
        score(i, 'with a very long name $i', 5000 - i, zone: 'Upper garden'),
    ];
    TriviaGameDto long(TriviaPhase phase) => TriviaGameDto(
      id: 'g1',
      phase: phase,
      number: 50,
      count: 50,
      question: phase == .finished
          ? null
          : AskedQuestionDto(
              text: LocalizedText({'en': words(maxTriviaQuestionLength)}),
              answers: [
                for (var i = 0; i < maxTriviaAnswers; i++)
                  LocalizedText({'en': words(maxTriviaAnswerLength)}),
              ],
              limit: const Duration(seconds: 20),
              left: phase == .question
                  ? const Duration(seconds: 9)
                  : Duration.zero,
              correct: phase == .reveal ? 0 : null,
              picks: phase == .reveal ? const [40, 0, 1, 2] : const [],
            ),
      teams: 60,
      answered: 43,
      scores: phase == .question ? const [] : many,
      mine: null,
    );

    await pump(tester);
    for (final phase in <TriviaPhase>[.question, .reveal, .finished]) {
      await show(tester, long(phase));
      expect(tester.takeException(), isNull, reason: phase.name);
      if (phase == .finished) {
        continue;
      }
      // The question uses the whole width. The letters of the test are twice as
      // wide as real ones, and still not tiny.
      final question = find.text(words(maxTriviaQuestionLength));
      expect(tester.getRect(question).width, greaterThan(1700));
      final layout = tester.renderObject<RenderBox>(question).size.width;
      final scale = tester.getRect(question).width / layout / 2;
      expect(scale, greaterThanOrEqualTo(0.4), reason: phase.name);
    }
  });

  for (final (brightness, seed, size) in [
    (Brightness.light, 0xFF1B5E20, const Size(1920, 1080)),
    (Brightness.dark, 0xFF6B2D5C, const Size(1280, 720)),
  ]) {
    testWidgets('is readable, ${brightness.name} at $size', (tester) async {
      await pump(tester, brightness: brightness, seed: seed, size: size);
      for (final phase in TriviaPhase.values) {
        await show(tester, game(phase));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    });
  }

  testWidgets('speaks Slovenian', (tester) async {
    repository.game = game(.reveal);
    await pump(tester, language: 'sl');
    await tester.pump();
    expect(find.text('Koliko nog ima pajek?'), findsOneWidget);
    expect(find.text('Miza 4, Garden'), findsOneWidget);
  });
}
