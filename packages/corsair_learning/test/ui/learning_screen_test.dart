import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_learning/src/ui/learning_texts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final course = LearningCourse(catalog, buildLearningPaths());
  final red = course.planOf('red')!;

  late List<LearningMatch> played;
  late List<DeckList> saved;

  Future<LearningCubit> pump(
    WidgetTester tester, {
    LearningProgress? progress,
    Size size = const Size(390, 5000),
    Brightness brightness = .light,
    int brand = 0xFF1D4ED8,
    double textScale = 1,
    String? unfinishedMatch,
  }) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    played = [];
    saved = [];
    final store = LearningStore(MemoryAppStorage());
    if (progress != null) {
      store.save(progress);
    }
    final cubit = LearningCubit(course: course, store: store);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RealmApp(
        title: 'Test',
        branding: AppBranding(name: 'Test', primaryColorArgb: brand),
        brightness: brightness,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: LearningScreen(
                catalog: catalog,
                cardBuilder: (card) => Text(card.name),
                onPlay: played.add,
                onSaveDeck: saved.add,
                unfinishedMatch: unfinishedMatch,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  LearningProgress at(int step, {int losses = 0}) => LearningProgress(
    pathId: 'red',
    paths: {'red': PathProgress(stepsWon: step, losses: losses)},
  );

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  test('every idea and topic is explained, with the word for Energy', () {
    for (final idea in LearningIdea.values) {
      final text = ideaText(idea, resource: 'Mana');
      expect(text.title, isNotEmpty);
      expect(text.text, endsWith('.'));
      expect('${text.title} ${text.text}', isNot(contains('Energy')));
    }
    for (final topic in LearningTopic.values) {
      expect(topicTitle(topic, resource: 'Mana'), isNot(contains('Energy')));
    }
  });

  test('no two steps of a path have the same name', () {
    for (final plan in course.plans) {
      final titles = [
        for (var i = 0; i < plan.steps.length; i++) stepTitle(plan, i),
      ];
      expect(titles.toSet(), hasLength(titles.length), reason: '$titles');
      for (var i = 0; i < plan.steps.length; i++) {
        expect(stepSummary(plan, i), isNotEmpty);
      }
    }
  });

  test('cards with the same name are told apart by their number', () {
    final cards = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        ...catalog.manifest.toJson(),
        'cards': [
          for (final card in catalog.manifest.cards)
            {
              ...card.toJson(),
              if (const {'EX02-003', 'EX02-016'}.contains(card.id))
                'name': 'Twin',
            },
        ],
      }),
    );
    final plan = LearningPlan(red.path, cards);
    expect(
      [for (var i = 0; i < 2; i++) stepTitle(plan, plan.growingSteps + i)],
      ['Upgrade: Twin (EX02-003)', 'Upgrade: Twin (EX02-016)'],
    );
  });

  testWidgets('choosing a Leader shows the first step and its match', (
    tester,
  ) async {
    await pump(tester);
    for (final plan in course.plans) {
      expect(find.text(plan.path.summary), findsOneWidget);
    }
    await tap(tester, 'corsair_learning_choose_red');
    expect(find.text('Step 1: Your first match'), findsOneWidget);
    expect(byName('corsair_learning_idea_attackLeader'), findsOneWidget);
    expect(byName('corsair_learning_upgrade'), findsNothing);
    expect(byName('corsair_learning_help'), findsNothing);

    await tap(tester, 'corsair_learning_play');
    expect(played.single.name, 'red/0/0');
    expect(played.single.extraCards, 0);
  });

  testWidgets('a win shows the next step, a loss says that nothing is lost', (
    tester,
  ) async {
    final cubit = await pump(tester, progress: at(0));
    cubit.matchEnded(cubit.match()!.name, won: false);
    await tester.pumpAndSettle();
    expect(find.text('Not this time'), findsOneWidget);
    cubit.matchEnded(cubit.match()!.name, won: true);
    await tester.pumpAndSettle();
    expect(find.text('You won! Here is the next step.'), findsOneWidget);
    expect(find.text('Step 2: Defend yourself'), findsOneWidget);
  });

  testWidgets('help after two losses goes into the match', (tester) async {
    await pump(tester, progress: at(1, losses: 2));
    await tap(tester, 'corsair_learning_help');
    await tap(tester, 'corsair_learning_play');
    expect(played.single.extraCards, helpCards);
  });

  testWidgets('the first match can start before anything is read', (
    tester,
  ) async {
    await pump(tester, progress: LearningProgress(pathId: 'red'));
    expect(find.text(teacherText(.fromTheStart)), findsOneWidget);
    await tap(tester, 'corsair_learning_play_now');
    expect(played.single.help, LessonHelp.fromTheStart);

    for (final (won, help) in const [
      (1, LessonHelp.showsMoves),
      (2, LessonHelp.letsThink),
      (5, LessonHelp.letsThink),
    ]) {
      await pump(
        tester,
        progress: LearningProgress(
          pathId: 'red',
          paths: {'red': PathProgress(stepsWon: won)},
        ),
      );
      expect(find.text(teacherText(help)), findsOneWidget);
      expect(byName('corsair_learning_play_now'), findsNothing);
      await tap(tester, 'corsair_learning_play');
      expect(played.single.help, help);
    }
  });

  testWidgets('a match that has begun goes on', (tester) async {
    await pump(tester, progress: at(1), unfinishedMatch: 'red/1/0');
    expect(find.text('Continue the match'), findsOneWidget);
    expect(byName('corsair_learning_ends_another'), findsNothing);
    await pump(tester, progress: at(1), unfinishedMatch: 'red/0/0');
    expect(find.text('Play the match'), findsOneWidget);
    expect(byName('corsair_learning_ends_another'), findsOneWidget);
    await pump(tester, progress: at(1));
    expect(byName('corsair_learning_ends_another'), findsNothing);
  });

  testWidgets('an upgrade says what it replaces and can be left out', (
    tester,
  ) async {
    final cubit = await pump(tester, progress: at(red.growingSteps));
    expect(find.textContaining('4 × Deckhand Recruit'), findsOneWidget);
    expect(byName('corsair_learning_deck_EX02-003'), findsOneWidget);
    await tap(tester, 'corsair_learning_upgrade');
    expect(byName('corsair_learning_deck_EX02-003'), findsNothing);
    expect(byName('corsair_learning_deck_EX01-009'), findsOneWidget);
    expect((cubit.state as LearningOnPath).progress.declined, {
      red.steps[red.growingSteps].upgrade!.id,
    });
    expect(find.text('Not in your deck.'), findsOneWidget);
    expect(find.textContaining('4 in your deck.'), findsNothing);
  });

  testWidgets('a match that began with other cards does not go on', (
    tester,
  ) async {
    final step = red.growingSteps;
    await pump(tester, progress: at(step), unfinishedMatch: 'red/$step/0');
    expect(find.text('Continue the match'), findsOneWidget);
    await tap(tester, 'corsair_learning_upgrade');
    expect(find.text('Play the match'), findsOneWidget);
    expect(byName('corsair_learning_ends_another'), findsOneWidget);
    await tap(tester, 'corsair_learning_upgrade');
    expect(find.text('Continue the match'), findsOneWidget);
  });

  testWidgets('only a complete deck can be saved', (tester) async {
    await pump(tester, progress: at(red.growingSteps - 2));
    expect(byName('corsair_learning_save_deck'), findsNothing);
    expect(
      find.textContaining('complete after step ${red.growingSteps - 1}'),
      findsOneWidget,
    );
    await pump(tester, progress: at(red.growingSteps - 1));
    await tap(tester, 'corsair_learning_save_deck');
    expect(validateDeck(saved.single, catalog), isEmpty);
  });

  testWidgets('done steps open again, locked ones do not', (tester) async {
    final cubit = await pump(tester, progress: at(2));
    await tap(tester, 'corsair_learning_step_0');
    expect((cubit.state as LearningOnPath).stepIndex, 0);
    expect(find.text('Play it again'), findsOneWidget);
    await tap(tester, 'corsair_learning_step_5');
    expect((cubit.state as LearningOnPath).stepIndex, 0);
    await tap(tester, 'corsair_learning_leave');
    expect(find.text('2 of 10 steps done'), findsOneWidget);
  });

  testWidgets('fits every size and brand, and is accessible', (tester) async {
    final handle = tester.ensureSemantics();
    for (final progress in [null, at(red.growingSteps, losses: 2)]) {
      for (final (size, brightness, brand, scale) in const [
        (Size(390, 5000), Brightness.light, 0xFF1D4ED8, 1.0),
        (Size(320, 6000), Brightness.dark, 0xFFF59E0B, 1.0),
        (Size(320, 12000), Brightness.light, 0xFFF59E0B, 2.0),
        (Size(740, 9000), Brightness.dark, 0xFF1D4ED8, 2.0),
        (Size(1280, 5000), Brightness.light, 0xFF1D4ED8, 1.0),
      ]) {
        await pump(
          tester,
          progress: progress,
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
    handle.dispose();
  });
}
