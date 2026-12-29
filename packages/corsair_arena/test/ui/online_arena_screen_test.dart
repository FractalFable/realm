import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../runs.dart';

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
  final engine = ArenaEngine(buildDefaultCorsairCatalog());

  late FakeOnlineArenaRepository repository;
  late List<String> opened;

  /// Shows what the server [says], or its error, or a page without an account.
  Future<void> pump(
    WidgetTester tester, {
    ApiResult<OnlineArenaDto>? says,
    Size size = const Size(1000, 2400),
    Brightness brightness = .light,
    int brand = 0xFF1D4ED8,
    double textScale = 1,
  }) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    opened = [];
    repository = FakeOnlineArenaRepository(
      isSignedIn: says != null,
      answer: (_, _) async => says!,
    );
    final cubit = OnlineArenaCubit(
      engine: engine,
      repository: repository,
      onMatchFound: opened.add,
    );
    addTearDown(cubit.close);
    await cubit.load();
    await tester.pumpWidget(
      RealmApp(
        key: UniqueKey(),
        title: 'Test',
        branding: AppBranding(name: 'Test', primaryColorArgb: brand),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: OnlineArenaScreen(
              cardBuilder: (card) => Text(card.name),
              smallCardBuilder: (card) => AspectRatio(
                aspectRatio: 0.72,
                child: Text(card.id, maxLines: 1),
              ),
              onOpenMatch: opened.add,
              onSaveDeck: (_) async => true,
              onSignIn: () => opened.add('sign in'),
              onOpenBots: () => opened.add('bots'),
            ),
          ),
        ),
      ),
    );
    // Not until it settles, because who waits sees something turn.
    await tester.pump(const Duration(seconds: 1));
  }

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(byName(name));
    await tester.pump(const Duration(milliseconds: 500));
  }

  ApiResult<OnlineArenaDto> error() =>
      Err(ApiError(code: .serviceUnavailable, message: 'The server is away.'));

  final deck = drafted(engine);

  final pages = <String, ApiResult<OnlineArenaDto>?>{
    'signed out': null,
    'a failure': error(),
    'no run yet': Ok(online(engine, null, best: 4)),
    'a lost run': Ok(online(engine, null, isLost: true)),
    'the choice of a Leader': Ok(online(engine, ArenaRun(seed: 7))),
    'the draft': Ok(online(engine, begun(engine))),
    'a deck': Ok(online(engine, deck)),
    'waiting': Ok(online(engine, deck, waitedMs: 65000)),
    'a match': Ok(online(engine, deck, matchId: 'm1')),
    'trades': Ok(online(engine, after(engine, deck, hasWon: true))),
    'the end': Ok(online(engine, engine.retire(deck), best: 3)),
  };

  testWidgets('the way to an account and to the bots', (tester) async {
    await pump(tester);
    await tap(tester, 'corsair_arena_sign_in');
    await tap(tester, 'corsair_arena_bots');
    expect(opened, ['sign in', 'bots']);
  });

  testWidgets('every button asks the server', (tester) async {
    for (final (page, button, call) in [
      ('a failure', 'corsair_arena_retry', 'load'),
      ('no run yet', 'corsair_arena_start', 'start'),
      ('the choice of a Leader', 'corsair_arena_leader_1', 'take'),
      ('the draft', 'corsair_arena_take_2', 'take'),
      ('a deck', 'corsair_arena_find', 'find'),
      ('waiting', 'corsair_arena_stop', 'stop'),
      ('the end', 'corsair_arena_again', 'start'),
    ]) {
      await pump(tester, says: pages[page]);
      final before = repository.calls.length;
      await tap(tester, button);
      expect(repository.calls.sublist(before), [call], reason: page);
    }
  });

  testWidgets('a match in the middle can be opened, but not given up here', (
    tester,
  ) async {
    await pump(tester, says: pages['a deck']);
    expect(byName('corsair_arena_end'), findsOneWidget);
    await pump(tester, says: pages['a match']);
    expect(byName('corsair_arena_end'), findsNothing);
    expect(byName('corsair_arena_find'), findsNothing);
    await tap(tester, 'corsair_arena_rejoin');
    expect(opened, ['m1']);
  });

  testWidgets('what did not work is no secret', (tester) async {
    await pump(tester, says: pages['a deck']);
    repository.answer = (_, _) async => error();
    await tap(tester, 'corsair_arena_find');
    expect(find.text('The server is away.'), findsOneWidget);
    expect(byName('corsair_arena_find'), findsOneWidget);
  });

  test('the longer the wait, the more opponents fit', () {
    String text(int wins, int seconds) =>
        arenaOpponents(wins, Duration(seconds: seconds));
    expect(text(1, 29), 'somebody who has won 1 match, like you');
    expect(text(0, 0), 'somebody who has won 0 matches, like you');
    expect(text(3, 30), 'somebody who has won 2 to 4 matches');
    expect(text(0, 60), 'somebody who has won 0 to 2 matches');
    expect(text(maxArenaWins - 1, 30), contains('${maxArenaWins - 2} to'));
    expect(text(3, 3600), 'anybody who is in the arena now');
  });

  const looks = [
    (Size(1920, 1080), Brightness.light, 0xFF1D4ED8, 1.0),
    (Size(1280, 900), Brightness.dark, 0xFF9A3412, 1.0),
    (Size(390, 844), Brightness.light, 0xFF9A3412, 1.0),
    (Size(320, 568), Brightness.dark, 0xFF1D4ED8, 2.0),
    (Size(667, 375), Brightness.light, 0xFF1D4ED8, 2.0),
  ];

  for (final MapEntry(key: name, value: says) in pages.entries) {
    testWidgets('$name fits every size and brand, and is accessible', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final (size, brightness, brand, scale) in looks) {
        await pump(
          tester,
          says: says,
          size: size,
          brightness: brightness,
          brand: brand,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(
          await controlsOutOfReach(
            () => tester.pump(const Duration(seconds: 1)),
          ),
          isEmpty,
          reason: '$size x$scale',
        );
      }
      handle.dispose();
    });
  }
}
