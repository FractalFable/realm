import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_art/src/widgets/slanted_bar.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:corsair_results/src/ui/results_look.dart';
import 'package:corsair_results/src/ui/results_summary.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

/// With the real letters, because those of tests are far too wide to say what
/// fits.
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
  setUpAll(_loadFonts);

  final catalog = buildDefaultCorsairCatalog();
  final leaders = [
    for (final card in catalog.byId.values)
      if (card.type == .leader) card,
  ];
  Finder key(String name) => find.byKey(ValueKey('corsair_results_$name'));
  Finder inside(String name, String text) =>
      find.descendant(of: key(name), matching: find.text(text));

  var ids = 0;
  List<PlayedResult> played(
    int wins,
    int losses, {
    String deck = 'Red Rush',
    int leader = 0,
    int opponent = 1,
    String mode = 'soloBot',
    String? difficulty = 'standard',
    bool? wentFirst = true,
  }) => [
    for (var i = 0; i < wins + losses; i++)
      PlayedResult(
        id: '${ids++}',
        mode: mode,
        difficulty: mode == 'soloBot' ? difficulty : null,
        startedAt: ids,
        deckName: deck,
        leaderId: leaders[leader].id,
        opponentLeaderId: leaders[opponent].id,
        wentFirst: wentFirst,
        won: i < wins,
      ),
  ];

  /// 12 matches with one deck and 3 with another, some against people.
  FakeResultRepository several() => FakeResultRepository(
    onDevice: () => [
      ...played(6, 2),
      ...played(1, 1, wentFirst: false, opponent: 2, difficulty: 'planning'),
      ...played(0, 3, deck: 'A Deck with a Rather Long Name', leader: 2),
    ],
    onlineResults: played(2, 0, mode: 'ranked', wentFirst: false),
  );

  Future<void> pump(
    WidgetTester tester,
    FakeResultRepository repository, {
    Size size = const Size(1280, 800),
    int seed = 0xFF1565C0,
    Brightness brightness = .light,
    double textScale = 1,
    VoidCallback? onBack,
    LeaderArtBuilder? art,
    VoidCallback? onTrain,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final cubit = ResultsCubit(repository);
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: ResultsScreen(
              catalog: catalog,
              art: art,
              onBack: onBack ?? () {},
              onTrain: onTrain,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('leads to the weak spots after a match against the bot', (
    tester,
  ) async {
    var trained = 0;
    await pump(tester, several(), onTrain: () => trained++);
    await tap(tester, 'train');
    expect(trained, 1);
    final people = FakeResultRepository(
      onlineResults: played(1, 0, mode: 'ranked'),
    );
    await pump(tester, people, onTrain: () => trained++);
    expect(key('train'), findsNothing);
  });

  final rush = 'deck_${leaders[0].baseCardId}_Red Rush';

  testWidgets('shows each rate with its number of matches', (tester) async {
    await pump(tester, several());
    expect(inside('total', '60%'), findsOneWidget);
    expect(inside('total', '9 of 15 won'), findsOneWidget);
    expect(inside('first', '6 of 11 won'), findsOneWidget);
    expect(inside('second', '3 of 4 won'), findsOneWidget);
    expect(inside(rush, '75%'), findsOneWidget);
    expect(inside(rush, '9 of 12 won'), findsOneWidget);
    expect(inside(rush, 'First: 75%, 6 of 8 won'), findsOneWidget);
    expect(inside(rush, 'Second: 75%, 3 of 4 won'), findsOneWidget);
    // Names come with the number of the card.
    expect(inside(rush, leaders[0].nameWithId), findsOneWidget);
    expect(
      inside('opponent_${leaders[1].baseCardId}', '8 of 13 won'),
      findsOneWidget,
    );
  });

  testWidgets('has stripes where a rate is mostly luck', (tester) async {
    await pump(tester, several(), brightness: .dark);
    SlantedBarPainter bar(String name) =>
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.descendant(
                      of: key(name),
                      matching: find.byType(RateBar),
                    ),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as SlantedBarPainter;
    final colors = tester.element(key('total')).colors;
    expect(bar(rush).isStriped, isFalse);
    expect(bar(rush).color, colors.leaf);
    final other = bar(
      'deck_${leaders[2].baseCardId}_A Deck with a Rather Long Name',
    );
    expect(other.isStriped, isTrue);
    expect(other.color, colors.ember);
    expect(find.textContaining('Striped: fewer than 10'), findsOneWidget);
    expect(find.textContaining('nobody chose'), findsNothing);
  });

  testWidgets('says in how many matches nobody chose who goes first', (
    tester,
  ) async {
    await pump(
      tester,
      FakeResultRepository(
        onDevice: () => [...played(2, 1), ...played(0, 2, wentFirst: null)],
      ),
    );
    expect(inside('total', '2 of 5 won'), findsOneWidget);
    expect(inside('first', '2 of 3 won'), findsOneWidget);
    expect(
      find.textContaining('In 2 of these matches, nobody chose'),
      findsOneWidget,
    );
  });

  testWidgets('shows the Leader of the chosen deck', (tester) async {
    await pump(
      tester,
      several(),
      art: (_, card, _, _) => Text('picture of ${card.id}'),
    );
    Finder summary(int leader) => find.descendant(
      of: find.byType(ResultSummary),
      matching: find.text('picture of ${leaders[leader].id}'),
    );
    expect(summary(0), findsOneWidget);
    await tap(
      tester,
      'deck_${leaders[2].baseCardId}_A Deck with a Rather Long Name',
    );
    expect(summary(2), findsOneWidget);
  });

  testWidgets('narrows down to one deck and back', (tester) async {
    await pump(tester, several());
    await tap(tester, rush);
    expect(inside('total', '9 of 12 won'), findsOneWidget);
    expect(
      inside('opponent_${leaders[1].baseCardId}', '8 of 10 won'),
      findsOneWidget,
    );
    expect(find.text('A Deck with a Rather Long Name'), findsNothing);
    await tap(tester, 'all_decks');
    expect(inside('total', '9 of 15 won'), findsOneWidget);
    expect(find.text('A Deck with a Rather Long Name'), findsOneWidget);
  });

  testWidgets('tells people, the bot, and its levels apart', (tester) async {
    await pump(tester, several());
    for (final (filter, count) in [
      ('people', '2 of 2 won'),
      ('bot', '7 of 13 won'),
      ('bot_planning', '1 of 2 won'),
      ('all', '9 of 15 won'),
    ]) {
      await tap(tester, 'filter');
      await tap(tester, 'filter_$filter');
      expect(inside('total', count), findsOneWidget, reason: filter);
    }
  });

  testWidgets('forgets a deck that a filter leaves out', (tester) async {
    await pump(tester, several());
    await tap(
      tester,
      'deck_${leaders[2].baseCardId}_A Deck with a Rather Long Name',
    );
    expect(inside('total', '0 of 3 won'), findsOneWidget);
    await tap(tester, 'filter');
    await tap(tester, 'filter_bot');
    expect(inside('total', '0 of 3 won'), findsOneWidget);
    await tap(tester, 'filter');
    await tap(tester, 'filter_people');
    expect(inside('total', '2 of 2 won'), findsOneWidget);
    await tap(tester, 'filter');
    await tap(tester, 'filter_all');
    expect(inside('total', '9 of 15 won'), findsOneWidget);
  });

  testWidgets('has no choice where there is only one kind', (tester) async {
    await pump(tester, FakeResultRepository(onDevice: () => played(1, 0)));
    expect(key('filter'), findsNothing);
    expect(inside('total', '100%'), findsOneWidget);
    expect(inside('second', 'No matches'), findsOneWidget);
    expect(find.textContaining('Sign in to see'), findsOneWidget);
  });

  testWidgets('says so if there is nothing yet', (tester) async {
    await pump(tester, FakeResultRepository(onlineResults: const []));
    expect(key('empty'), findsOneWidget);
    expect(key('total'), findsNothing);
    expect(find.textContaining('Sign in to see'), findsNothing);
  });

  testWidgets('says that online matches are missing, and tries again', (
    tester,
  ) async {
    final repository = several()
      ..error = ApiError(code: .networkError, message: 'No connection.');
    await pump(tester, repository);
    expect(find.textContaining('No connection.'), findsOneWidget);
    expect(inside('total', '7 of 13 won'), findsOneWidget);
    repository.error = null;
    await tap(tester, 'retry');
    expect(key('incomplete'), findsNothing);
    expect(inside('total', '9 of 15 won'), findsOneWidget);
  });

  testWidgets('shows only the number of a Leader that it does not know', (
    tester,
  ) async {
    await pump(
      tester,
      FakeResultRepository(
        onDevice: () => [
          const PlayedResult(
            id: 'x',
            mode: 'soloBot',
            startedAt: 1,
            deckName: 'Old',
            leaderId: 'GONE-001',
            opponentLeaderId: 'GONE-002',
            wentFirst: null,
            won: true,
          ),
        ],
      ),
    );
    expect(inside('deck_GONE-001_Old', 'GONE-001'), findsOneWidget);
    expect(inside('opponent_GONE-002', 'GONE-002'), findsOneWidget);
    expect(find.textContaining('First:'), findsNothing);
  });

  testWidgets('leads back', (tester) async {
    var isBack = false;
    await pump(tester, several(), onBack: () => isBack = true);
    await tap(tester, 'back');
    expect(isBack, isTrue);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(390, 844), 1.0),
    (Size(320, 568), 2.0),
    (Size(667, 375), 2.0),
    (Size(1920, 1080), 1.0),
  ]) {
    for (final (brightness, seed) in const [
      (Brightness.light, 0xFF1565C0),
      (Brightness.dark, 0xFFB71C1C),
    ]) {
      testWidgets('fits and is accessible: $size, ×$scale, $brightness', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final repository = several()
          ..error = ApiError(code: .networkError, message: 'No connection.');
        await pump(
          tester,
          repository,
          size: size,
          textScale: scale,
          brightness: brightness,
          seed: seed,
          onTrain: () {},
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        handle.dispose();
      });
    }
  }
}
