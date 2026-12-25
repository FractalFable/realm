import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_trivia/src/ui/trivia_strings.dart';
import 'package:tavern_trivia/tavern_trivia.dart';

import '../sample_trivia.dart';

Finder control(String name) => find.byKey(ValueKey('tavern_trivia_$name'));

void main() {
  late FakeTriviaRepository repository;
  setUp(() => repository = FakeTriviaRepository());

  Future<void> pump(
    WidgetTester tester, {
    String language = 'en',
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => TriviaCubit(repository, code: sampleCode)..start(),
        child: MaterialApp(
          theme: buildRealmTheme(
            AppBranding(name: 'Example Venue', primaryColorArgb: seed),
            brightness: brightness,
          ),
          home: Scaffold(body: TriviaButton(languageCode: language)),
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets the app ask again.
  Future<void> next(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(control('button'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('a table plays from the lobby to the end', (tester) async {
    await pump(tester);
    expect(control('button'), findsNothing);
    repository
      ..game = game(.lobby)
      ..joined = game(.lobby, mine: mine());
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    await open(tester);
    expect(find.text('Your table is in!'), findsOneWidget);
    expect(find.text('Tables playing: 3'), findsOneWidget);

    repository
      ..game = game(.question, mine: mine())
      ..answered = game(.question, mine: mine(answer: 1));
    await next(tester);
    expect(find.text('Question 1 of 2'), findsOneWidget);
    // Read out as soon as it is there.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.liveRegion == true &&
            widget.properties.header == true,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('The faster'), findsOneWidget);
    await tester.tap(control('answer_1'));
    await tester.pump();
    expect(repository.answers.single.answer, 1);
    expect(find.textContaining('has answered'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Your answer')), findsOneWidget);
    await tester.tap(control('answer_0'));
    expect(repository.answers, hasLength(1));

    final after = score(2, '7', 95);
    repository.game = game(
      .reveal,
      mine: mine(answer: 1, points: 95, score: after),
    );
    await next(tester);
    expect(find.text('Right! +95 points'), findsOneWidget);
    expect(find.text('Your table: place 2, 95 points'), findsOneWidget);
    // Or the color of the guest's own table stays when the page scrolls.
    final row = find.widgetWithText(ListTile, 'Table 7');
    expect(tester.widget<ListTile>(row).selected, isTrue);
    expect(
      find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.ancestor(of: row, matching: find.byType(Material)).first,
      ),
      findsOneWidget,
    );
    expect(find.text('Table 4, Garden'), findsOneWidget);

    repository.game = game(.finished, mine: mine(score: after));
    await next(tester);
    expect(find.text('Final scores'), findsOneWidget);
    repository.game = null;
    await next(tester);
    expect(find.textContaining('no quiz at the moment'), findsOneWidget);
    await tester.tap(control('back_button'));
    await tester.pumpAndSettle();
    expect(control('button'), findsNothing);
  });

  testWidgets('nobody can answer when time is up', (tester) async {
    repository.game = game(
      .question,
      left: const Duration(milliseconds: 900),
      mine: mine(),
    );
    await pump(tester);
    await open(tester);
    expect(find.text('1 s'), findsOneWidget);
    repository.game = game(.question, left: Duration.zero, mine: mine());
    await next(tester);
    expect(find.text('Time is up'), findsOneWidget);
    await tester.tap(control('answer_1'));
    expect(repository.answers, isEmpty);
    repository.game = game(.reveal, mine: mine());
    await next(tester);
    expect(find.text('Your table did not answer.'), findsOneWidget);
    repository.game = game(.reveal, mine: mine(answer: 0, points: 0));
    await next(tester);
    expect(find.text('Not this time.'), findsOneWidget);
  });

  testWidgets('an answer that got lost can be sent again', (tester) async {
    repository.game = game(.question, mine: mine());
    await pump(tester);
    await open(tester);
    repository.errors.add(offline);
    await tester.tap(control('answer_0'));
    await tester.pump();
    expect(find.textContaining('did not arrive'), findsOneWidget);
    await tester.tap(control('answer_1'));
    expect(repository.answers.last.answer, 1);
  });

  testWidgets('the countdown goes on after scrolling away', (tester) async {
    repository.game = game(.question, mine: mine());
    await pump(tester, size: const Size(320, 300));
    await open(tester);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -400),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(control('left').hitTestable(), findsNothing);
    expect(control('left'), findsOneWidget);
  });

  testWidgets('says what is wrong, in Slovenian', (tester) async {
    repository
      ..game = game(.lobby)
      ..errors.addAll([null, null, unknown]);
    await pump(tester, language: 'sl');
    expect(find.text('Kviz poteka: igrajte z nami'), findsOneWidget);
    await open(tester);
    expect(find.textContaining('Znova skenirajte'), findsOneWidget);
    expect(find.text('Vaša miza je v igri!'), findsNothing);
  });

  testWidgets('hardly asks while the phone is in a pocket', (tester) async {
    repository.game = game(.lobby, mine: mine());
    await pump(tester);
    await open(tester);
    tester.binding
      ..handleAppLifecycleStateChanged(.inactive)
      ..handleAppLifecycleStateChanged(.hidden);
    await tester.pump(const Duration(seconds: 1));
    final before = repository.fetches;
    await tester.pump(const Duration(seconds: 10));
    expect(repository.fetches, before);
    tester.binding
      ..handleAppLifecycleStateChanged(.inactive)
      ..handleAppLifecycleStateChanged(.resumed);
    await tester.pump();
    expect(repository.fetches, before + 1);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.fetches, before + 2);
  });

  testWidgets('counts points the way each language does', (tester) async {
    for (final (language, points, text) in [
      ('sl', 95, 'Vaša miza: 2. mesto, 95 točk'),
      ('sl', 101, 'Vaša miza: 2. mesto, 101 točka'),
      ('sl', 202, 'Vaša miza: 2. mesto, 202 točki'),
      ('sl', 104, 'Vaša miza: 2. mesto, 104 točke'),
      ('sl', 111, 'Vaša miza: 2. mesto, 111 točk'),
      ('de', 1, 'Ihr Tisch: Platz 2, 1 Punkt'),
      ('de', 95, 'Ihr Tisch: Platz 2, 95 Punkte'),
      ('it', 1, 'Il tuo tavolo: 2º posto, 1 punto'),
      ('it', 95, 'Il tuo tavolo: 2º posto, 95 punti'),
      ('hr', 95, 'Vaš stol: 2. mjesto, 95 bodova'),
      ('hr', 121, 'Vaš stol: 2. mjesto, 121 bod'),
      ('hr', 104, 'Vaš stol: 2. mjesto, 104 boda'),
      ('hr', 111, 'Vaš stol: 2. mjesto, 111 bodova'),
      ('hr', 212, 'Vaš stol: 2. mjesto, 212 bodova'),
    ]) {
      repository.game = game(.reveal, mine: mine(score: score(2, '7', points)));
      await pump(tester, language: language);
      await open(tester);
      expect(find.text(text), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('fits on a small phone in every language', (tester) async {
    for (final GuestLanguage(:name) in GuestLanguage.values) {
      final strings = TriviaStrings.fromCode(name);
      expect(strings.name, name);
      repository.game = game(.lobby, mine: mine());
      await pump(tester, language: name, size: const Size(320, 568));
      await open(tester);
      expect(find.text(strings.lobby), findsOneWidget);
      for (final (step, text) in [
        (game(.question, mine: mine()), strings.chooseFast),
        (game(.question, mine: mine(answer: 0)), strings.answered),
        (game(.reveal, mine: mine()), strings.noAnswer),
        (
          game(.finished, mine: mine(score: sampleScores[1])),
          strings.finalScores,
        ),
      ]) {
        repository.game = step;
        await next(tester);
        expect(find.text(text), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('says who has won', (tester) async {
    repository.game = game(
      .finished,
      mine: mine(score: score(1, '4', 180, zone: 'Garden')),
    );
    await pump(tester);
    expect(find.text('Quiz: see who has won'), findsOneWidget);
    await open(tester);
    expect(find.text('Your table has won!'), findsOneWidget);
  });

  for (final (brightness, seed, size) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, const Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, const Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      repository.game = game(.lobby, mine: mine());
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await open(tester);
      await check();
      for (final step in [
        game(.question, mine: mine()),
        game(.question, mine: mine(answer: 0)),
        game(.reveal, mine: mine(answer: 0, points: 0, score: sampleScores[1])),
        game(.finished, mine: mine(score: sampleScores[1])),
      ]) {
        repository.game = step;
        await next(tester);
        await check();
      }
      semantics.dispose();
    });
  }
}
