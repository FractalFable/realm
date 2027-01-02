import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

CorsairDependencies _testDependencies({
  FakePlayerAuthRepository? authRepository,
  FakeLobbyRepository? lobbyRepository,
  FakeMatchSessionRepository? matchRepository,
  DeckRepository? deckRepository,
  CatalogRepository? catalogRepository,
  AppBranding? branding,
  AppStorage? storage,
}) => CorsairDependencies.offline(
  catalogRepository: catalogRepository ?? const FakeCatalogRepository(),
  deckRepository: deckRepository ?? LocalDeckRepository(),
  authRepository: authRepository ?? FakePlayerAuthRepository(),
  lobbyRepository: lobbyRepository ?? FakeLobbyRepository.preview(),
  matchRepository: matchRepository ?? FakeMatchSessionRepository(),
  branding: branding,
  storage: storage,
);

void main() {
  testWidgets(
    'renders light and dark themes with interactive toggle and custom branding',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = _testDependencies(
        branding: AppBranding(
          name: 'Example Corsair',
          primaryColorArgb: 0xFF0E6BA8,
        ),
      );

      await tester.pumpWidget(
        CorsairApp(dependencies: deps, brightness: .light),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('corsair_shell_scaffold')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('corsair_nav_rail')), findsOneWidget);
      expect(find.byKey(const ValueKey('corsair_nav_bar')), findsNothing);
      expect(find.text('Example Corsair'), findsOneWidget);

      final lightStyle = RealmStyle.of(
        tester.element(find.byKey(const ValueKey('corsair_shell_scaffold'))),
      );
      expect(lightStyle.brightness, Brightness.light);

      // Change to dark in the settings.
      await tester.tap(find.byKey(const ValueKey('corsair_settings_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('corsair_look_dark')));
      await tester.pumpAndSettle();

      final darkStyle = RealmStyle.of(
        tester.element(find.byKey(const ValueKey('corsair_shell_scaffold'))),
      );
      expect(darkStyle.brightness, Brightness.dark);

      // Back to light.
      await tester.tap(find.byKey(const ValueKey('corsair_look_light')));
      await tester.pumpAndSettle();

      final restoredStyle = RealmStyle.of(
        tester.element(find.byKey(const ValueKey('corsair_shell_scaffold'))),
      );
      expect(restoredStyle.brightness, Brightness.light);
    },
  );

  testWidgets('keeps the colors that the player likes', (tester) async {
    final deps = CorsairDependencies.offline(
      catalogRepository: const FakeCatalogRepository(),
      storage: MemoryAppStorage(),
    );
    RealmStyle style() => RealmStyle.of(
      tester.element(find.byKey(const ValueKey('corsair_shell_scaffold'))),
    );
    Future<void> open() async {
      await tester.pumpWidget(
        CorsairApp(key: UniqueKey(), dependencies: deps, brightness: .light),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String name) async {
      final control = find.byKey(ValueKey('corsair_$name'));
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    // Everything fits on the smallest phone.
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await open();
    expect(tester.takeException(), isNull);
    final standard = style().colors.brand;
    await tap('settings_button');
    await tap('look_app_color_crimson');
    await tap('look_dark');
    await tap('settings_back');
    final chosen = style();
    expect(chosen.brightness, Brightness.dark);

    await open();
    expect(style().brightness, Brightness.dark);
    expect(style().colors.brand, chosen.colors.brand);
    await tap('settings_button');
    await tap('look_light');
    await open();
    expect(style().brightness, Brightness.light);
    expect(style().colors.brand, isNot(standard));
    await tap('settings_button');
    await tap('look_app_color_default');
    await tap('settings_back');
    expect(style().colors.brand, standard);
  });

  testWidgets(
    'switches between compact NavigationBar and expanded NavigationRail and '
    'meets accessibility guidelines across Lobby, Decks, Catalog, and Solo',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        // Compact phone viewport (< 600): uses NavigationBar.
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          CorsairApp(dependencies: _testDependencies(), brightness: .light),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('corsair_nav_bar')), findsOneWidget);
        expect(find.byKey(const ValueKey('corsair_nav_rail')), findsNothing);
        expect(
          find.byKey(const ValueKey('corsair_quick_solo_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_quick_goldfish_button')),
          findsOneWidget,
        );

        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        // Expanded desktop viewport (>= 600): uses NavigationRail.
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('corsair_nav_rail')), findsOneWidget);
        expect(find.byKey(const ValueKey('corsair_nav_bar')), findsNothing);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        // Navigate Lobby -> Decks.
        await tester.tap(find.byKey(const ValueKey('corsair_nav_decks')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_decks_expanded_layout')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_decks_play_solo_button')),
          findsOneWidget,
        );

        // Navigate Decks -> Meta, which offers the saved decks.
        await tester.tap(find.byKey(const ValueKey('corsair_nav_meta')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_meta_simulate')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_meta_include_starter-red')),
          findsOneWidget,
        );

        // Navigate Meta -> Catalog.
        await tester.tap(find.byKey(const ValueKey('corsair_nav_catalog')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_catalog_pack_name')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Corsair Horizons Starter Set'),
          findsOneWidget,
        );

        // Navigate Catalog -> Decks -> Play Solo -> GameTableScreen.
        await tester.tap(find.byKey(const ValueKey('corsair_nav_decks')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_play_solo_button')),
        );
        await tester.pumpAndSettle();

        // Playmat opens full-screen (shell nav rail hidden) with Solo Bot active.
        expect(find.byKey(const ValueKey('corsair_nav_rail')), findsNothing);
        expect(find.text('Solo Bot'), findsWidgets);
        expect(find.byKey(const ValueKey('corsair_back')), findsOneWidget);

        // Tap Back to return to Lobby.
        await tester.tap(find.byKey(const ValueKey('corsair_back')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('corsair_nav_rail')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('corsair_quick_solo_button')),
          findsOneWidget,
        );
      } finally {
        await tester.binding.setSurfaceSize(null);
        semantics.dispose();
      }
    },
  );

  testWidgets('a match that was played can be reviewed later', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Finder key(String name) => find.byKey(ValueKey(name));
    final storage = MemoryAppStorage();
    final logs = MatchLogStore(storage);
    await tester.pumpWidget(
      CorsairApp(
        dependencies: .offline(storage: storage, matchLogs: logs),
      ),
    );
    await tester.pumpAndSettle();
    expect(key('corsair_review_matches_button'), findsNothing);

    await tester.tap(key('corsair_quick_solo_button'));
    await tester.pumpAndSettle();
    final table = tester.element(find.byType(GameTableScreen));
    await table.read<TableCubit>().concede();
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_back'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(key('corsair_review_matches_button'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_review_matches_button'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_played_match_${logs.ids.single}'));
    // Its review runs in isolates, which a test with a fake clock never hears of.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Match review: '), findsOneWidget);
    expect(key('corsair_replay_bar'), findsOneWidget);

    // Something else can be tried from there, which is no match to review.
    await tester.tap(key('corsair_review_play_from_here'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('does not count'), findsOneWidget);
    final tried = tester.element(find.byType(GameTableScreen));
    await tried.read<TableCubit>().concede();
    await tester.pump(const Duration(seconds: 1));
    expect(logs.ids, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(key('corsair_match_end_close'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(key('corsair_back_to_review'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Match review: '), findsOneWidget);
  });

  testWidgets('solo play uses the deck that the lobby shows', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CorsairApp(dependencies: _testDependencies()));
    await tester.pumpAndSettle();
    final changeDeck = find.byKey(
      const ValueKey('corsair_lobby_change_deck_button'),
    );
    await tester.ensureVisible(changeDeck);
    await tester.pumpAndSettle();
    await tester.tap(changeDeck);
    await tester.pumpAndSettle();
    final green = buildStarterDeck(.green);
    await tester.tap(find.textContaining(green.name));
    await tester.pumpAndSettle();
    final quickSolo = find.byKey(const ValueKey('corsair_quick_solo_button'));
    await tester.ensureVisible(quickSolo);
    await tester.pumpAndSettle();
    await tester.tap(quickSolo);
    await tester.pumpAndSettle();
    final table = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    expect(table.localReplayRecord?.p1Deck.leaderId, green.leaderId);
    expect(
      table.localReplayRecord?.p1Deck.mainDeck.map((e) => (e.cardId, e.count)),
      unorderedEquals(green.mainDeck.map((e) => (e.cardId, e.count))),
    );
  });

  testWidgets('the bot can play a deck that the player built', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final green = buildStarterDeck(.green);
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(
          deckRepository: FakeDeckRepository(
            initialDecks: [
              SavedDeckDto(
                id: 'own',
                name: 'Own Deck',
                leaderId: green.leaderId,
                mainDeck: green.mainDeck,
                isValid: true,
                updatedAt: DateTime.utc(2026, 12, 27),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_solo_setup_button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_opponent_deck')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      _deckRow('corsair_solo_setup_opponent_deck', 'Own Deck'),
    );
    await tester.pumpAndSettle();
    await tester.tap(_deckRow('corsair_solo_setup_opponent_deck', 'Own Deck'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_start_button')),
    );
    await tester.pumpAndSettle();
    final table = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    expect(table.localReplayRecord?.p2Deck.name, 'Own Deck');
  });

  testWidgets('a deck that the cards do not allow is not offered to play', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final green = buildStarterDeck(.green);
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(
          deckRepository: FakeDeckRepository(
            initialDecks: [
              SavedDeckDto(
                id: 'stale',
                name: 'Stale Deck',
                leaderId: green.leaderId,
                // The server called it legal, with a card that is gone now.
                mainDeck: const [DeckEntry(cardId: 'EX99-001', count: 50)],
                isValid: true,
                updatedAt: DateTime.utc(2026, 12, 26),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Stale Deck'), findsNothing);
    expect(
      find.textContaining('Solo matches use a starter deck'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('corsair_quick_solo_button')));
    await tester.pumpAndSettle();
    final table = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    expect(
      table.localReplayRecord?.p1Deck.leaderId,
      buildStarterDeck(.red).leaderId,
    );
  });

  testWidgets('launches Goldfish, Online Match, and Replay routes cleanly', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final matchRepo = FakeMatchSessionRepository();
    addTearDown(matchRepo.dispose);

    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(
          matchRepository: matchRepo,
          // Replays need an account.
          authRepository: FakePlayerAuthRepository(
            session: const SessionDto(
              accountId: 'acc-1',
              email: 'captain@example.com',
              role: .member,
              idleMinutes: 60,
            ),
          ),
        ),
        brightness: .dark,
      ),
    );
    await tester.pumpAndSettle();

    // Launch Goldfish from Quick Play strip.
    final goldfish = find.byKey(
      const ValueKey('corsair_quick_goldfish_button'),
    );
    await tester.ensureVisible(goldfish);
    await tester.pumpAndSettle();
    await tester.tap(goldfish);
    await tester.pumpAndSettle();
    expect(find.text('Goldfish'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('corsair_back')));
    await tester.pumpAndSettle();

    // Watch preview replay from Lobby -> /replay route.
    final watchReplay = find.byKey(
      const ValueKey('corsair_lobby_watch_replay_match-preview-1'),
    );
    await tester.ensureVisible(watchReplay);
    await tester.pumpAndSettle();
    await tester.tap(watchReplay);
    // Its review runs in isolates, which a test with a fake clock never hears of.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Match review: '), findsOneWidget);
    expect(find.text('Captain'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('corsair_back')));
    await tester.pumpAndSettle();

    // Navigate directly to /match/:matchId and verify TableCubit connects.
    tester
        .element(find.byKey(const ValueKey('corsair_shell_scaffold')))
        .go(CorsairRoutes.match('match-live-99'));
    await tester.pump();
    await tester.pump();

    expect(matchRepo.connectedMatchIds, contains('match-live-99'));
    expect(find.text('Connecting to Match'), findsWidgets);
    expect(find.text('Joining match match-live-99...'), findsOneWidget);
  });

  testWidgets('who leaves an online match finds the way back on every tab', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    final lobby = FakeLobbyRepository();
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(
          lobbyRepository: lobby,
          matchRepository: server,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final banner = find.byKey(const ValueKey('corsair_lobby_rejoin_banner'));
    expect(banner, findsNothing);

    // The server says nothing about the start, as after a lost connection.
    lobby.activeMatch = ActiveMatchSummaryDto(
      matchId: 'mine',
      seat: .p1,
      mode: 'room',
      opponentHandle: 'Rival',
      startedAt: DateTime.utc(2026),
    );
    tester
        .element(find.byKey(const ValueKey('corsair_shell_scaffold')))
        .go(CorsairRoutes.match('mine'));
    // The page that connects has a spinner, so nothing settles.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.connectedMatchIds, ['mine']);

    tester.element(find.byType(GameTableScreen)).go(CorsairRoutes.lobby);
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);

    await tester.tap(find.text('Decks'));
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('corsair_lobby_rejoin_match_button')),
    );
    await tester.pump();
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(server.connectedMatchIds, ['mine', 'mine']);
  });

  testWidgets('a match that is found opens from any page, once', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    final lobby = FakeLobbyRepository();
    final room = (await lobby.createRoom(
      const CreateRoomRequest(
        title: 'Friday',
        visibility: .privateRoom,
        deckId: 'starter-red',
      ),
    )).valueOrNull!;
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(
          lobbyRepository: lobby,
          matchRepository: server,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decks'));
    await tester.pumpAndSettle();

    void join() => lobby
      ..setRooms([
        RoomSummaryDto(
          id: room.id,
          code: room.code,
          title: room.title,
          visibility: room.visibility,
          status: .active,
          hostHandle: room.hostHandle,
          guestHandle: 'Rival',
          allowSpectators: true,
          matchId: 'found',
          createdAt: room.createdAt,
          isHost: true,
        ),
      ])
      ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
    join();
    // The page that connects has a spinner, so nothing settles.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.connectedMatchIds, ['found']);

    tester.element(find.byType(GameTableScreen)).go(CorsairRoutes.lobby);
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    join();
    await tester.pumpAndSettle();
    expect(find.byType(CorsairLobbyScreen), findsOneWidget);
    expect(server.connectedMatchIds, ['found']);
  });

  testWidgets('a rematch opens the next match, and not another time', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    await tester.pumpWidget(
      CorsairApp(dependencies: _testDependencies(matchRepository: server)),
    );
    await tester.pumpAndSettle();
    tester
        .element(find.byKey(const ValueKey('corsair_shell_scaffold')))
        .go(CorsairRoutes.match('first'));
    await tester.pump();
    await tester.pump();

    final catalog = buildDefaultCorsairCatalog();
    MatchSnapshotMessage snapshot(String matchId, {required bool isOver}) {
      final match = GameEngine(catalog)
          .createMatch(
            matchId: matchId,
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: 5,
          )
          .valueOrNull!;
      return MatchSnapshotMessage(
        state: projectGameState(
          isOver
              ? match.copyWith(
                  phase: .gameOver,
                  clearPrompt: true,
                  winner: .p1,
                  endReason: .concede,
                )
              : match,
          .p1,
        ),
        p1Handle: 'Captain',
        p2Handle: 'Rival',
      );
    }

    const started = MatchRematchMessage(
      asked: false,
      opponentAsked: false,
      opponentHere: true,
      wasRated: false,
      nextMatchId: 'second',
    );
    server
      ..emit(snapshot('first', isOver: true))
      ..emit(started);
    // The page that connects has a spinner, so nothing settles. The old stream
    // closes outside of the test's clock.
    await tester.pump();
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(server.connectedMatchIds, ['first', 'second']);

    server.emit(snapshot('second', isOver: false));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_game_over_banner')),
      findsNothing,
    );
    expect(server.connectedMatchIds, ['first', 'second']);

    // Leaving without the button of the table, as with the browser's way back.
    expect(server.isConnected, isTrue);
    tester.element(find.byType(GameTableScreen)).go(CorsairRoutes.lobby);
    await tester.pump();
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(server.isConnected, isFalse);
  });

  testWidgets('Account tab renders SignIn when signed out and Profile when '
      'signed in', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final authRepo = FakePlayerAuthRepository();
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(authRepository: authRepo),
        initialLocation: CorsairRoutes.auth,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CorsairSignInScreen), findsOneWidget);

    // Sign in through the shared PlayerAuthCubit -> switches to Profile screen.
    final context = tester.element(find.byType(CorsairSignInScreen));
    final meta = context.read<MetaCubit>()
      ..setIncluded('starter-red', isIncluded: false);
    await context.read<PlayerAuthCubit>().signIn(
      email: 'captain@example.com',
      password: 'fair winds ahead',
    );
    await tester.pumpAndSettle();

    expect(find.byType(CorsairProfileScreen), findsOneWidget);
    expect(find.text('captain'), findsWidgets);
    // The Meta tab starts afresh with the decks of the account.
    expect(meta.state.decks, isNotEmpty);
    expect(meta.state.included.length, meta.state.decks.length);
  });

  testWidgets('unsaved deck changes outlive a sign-in and new cards, and '
      'signing out asks first', (tester) async {
    Finder key(String name) => find.byKey(ValueKey(name));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(),
        initialLocation: CorsairRoutes.auth,
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(key('corsair_shell_scaffold'));
    DeckBuilderCubit decks() => context.read<DeckBuilderCubit>();
    int cards() => (decks().state as DeckBuilderReady).totalMainDeckCards;

    decks().removeCard('EX01-002');
    await context.read<PlayerAuthCubit>().signIn(
      email: 'captain@example.com',
      password: 'fair winds ahead',
    );
    await tester.pumpAndSettle();
    expect(cards(), 49);

    final before = decks();
    await context.read<CatalogCubit>().importPackJson(
      jsonEncode(
        CardPackManifest(
          packId: 'ex02-custom',
          name: 'Custom Skyfleet Pack',
          version: '2.0.0',
          cards: buildStarterPackManifest().cards,
        ).toJson(),
      ),
    );
    await tester.pumpAndSettle();
    expect(decks(), isNot(same(before)));
    expect(cards(), 49);

    Future<void> signOut(String answer) async {
      await tester.ensureVisible(key('corsair_profile_sign_out_button'));
      await tester.pumpAndSettle();
      await tester.tap(key('corsair_profile_sign_out_button'));
      await tester.pumpAndSettle();
      await tester.tap(key(answer));
      await tester.pumpAndSettle();
    }

    await signOut('corsair_decks_leave_cancel');
    expect(find.byType(CorsairProfileScreen), findsOneWidget);
    expect(cards(), 49);
    // The next player does not get to see them.
    await signOut('corsair_decks_leave_discard');
    expect(find.byType(CorsairSignInScreen), findsOneWidget);
    expect(cards(), 50);
  });

  testWidgets('closing the window asks about unsaved deck changes', (
    tester,
  ) async {
    Finder key(String name) => find.byKey(ValueKey(name));
    await tester.pumpWidget(CorsairApp(dependencies: _testDependencies()));
    await tester.pumpAndSettle();
    Future<AppExitResponse> close() => tester.binding.handleRequestAppExit();
    expect(await close(), AppExitResponse.exit);

    tester
        .element(key('corsair_shell_scaffold'))
        .read<DeckBuilderCubit>()
        .removeCard('EX01-002');
    final first = close();
    await tester.pumpAndSettle();
    // Whoever presses it again still has the question to answer.
    expect(await close(), AppExitResponse.cancel);
    expect(key('corsair_decks_leave_dialog'), findsOneWidget);
    await tester.tap(key('corsair_decks_leave_cancel'));
    await tester.pumpAndSettle();
    expect(await first, AppExitResponse.cancel);

    final second = close();
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_decks_leave_discard'));
    await tester.pumpAndSettle();
    expect(await second, AppExitResponse.exit);
  });

  testWidgets('an invite link opens registration, then the profile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = FakePlayerAuthRepository(
      config: const CorsairConfigDto(registrationMode: .inviteOnly),
    );
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(authRepository: auth),
        initialLocation: '/invite/code-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('code-1'), findsOneWidget);

    Finder field(String name) =>
        find.byKey(ValueKey('corsair_auth_${name}_field'));
    await tester.enterText(field('email'), 'sailor@example.com');
    await tester.enterText(field('handle'), 'Starboard');
    await tester.enterText(field('password'), 'harbor-lantern-compass');
    await tester.tap(find.byKey(const ValueKey('corsair_auth_submit_button')));
    await tester.pumpAndSettle();
    expect(find.byType(CorsairProfileScreen), findsOneWidget);

    // Signing out does not offer the used invite again.
    final context = tester.element(find.byType(CorsairProfileScreen));
    await context.read<PlayerAuthCubit>().signOut();
    await tester.pumpAndSettle();
    expect(find.byType(CorsairSignInScreen), findsOneWidget);
    expect(find.text('code-1'), findsNothing);
  });

  testWidgets('a link for a new password signs in, then shows the profile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(
          authRepository: FakePlayerAuthRepository(),
        ),
        initialLocation: '/reset/token-1',
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('corsair_password_new_field')),
      'harbor-lantern-compass',
    );
    await tester.tap(
      find.byKey(const ValueKey('corsair_password_submit_button')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CorsairProfileScreen), findsOneWidget);

    // The used link does not come back.
    final context = tester.element(find.byType(CorsairProfileScreen));
    await context.read<PlayerAuthCubit>().signOut();
    await tester.pumpAndSettle();
    expect(find.byType(CorsairSignInScreen), findsOneWidget);
  });

  testWidgets('a late answer to a new password leaves other pages open', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = FakePlayerAuthRepository();
    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(authRepository: auth),
        initialLocation: '/reset/token-1',
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(CorsairResetPasswordScreen));
    final cubit = context.read<PlayerAuthCubit>();
    final answer = Completer<void>();
    auth.delay = answer.future;
    await tester.enterText(
      find.byKey(const ValueKey('corsair_password_new_field')),
      'harbor-lantern-compass',
    );
    await tester.tap(
      find.byKey(const ValueKey('corsair_password_submit_button')),
    );
    await tester.pump();
    context.go(CorsairRoutes.catalog);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    answer.complete();
    await tester.pumpAndSettle();
    expect(cubit.state, isA<PlayerAuthSignedIn>());
    expect(find.byType(CorsairProfileScreen), findsNothing);
    expect(find.byType(CatalogScreen), findsOneWidget);
  });

  testWidgets('without an answer, starts with the built-in cards', (
    tester,
  ) async {
    // Every request fails in a widget test.
    final api = ApiClient(
      config: ClientEndpointConfig.resolve(
        webOrigin: Uri.parse('http://localhost'),
      ),
    );
    addTearDown(api.close);
    final catalog = (await tester.runAsync(
      () => ServerCards.load(api, StoredLongTexts(MemoryAppStorage())),
    ))?.catalog;
    expect(catalog?.byId.keys, buildDefaultCorsairCatalog().byId.keys);
    expect(
      await tester.runAsync(() => loadServerBranding(api, MemoryAppStorage())),
      isNull,
    );
  });

  testWidgets('has the name that the operator chose', (tester) async {
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(
          branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF0A0B0C),
        ),
        initialLocation: CorsairRoutes.auth,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Example'), findsWidgets);
    expect(find.textContaining('Corsair'), findsNothing);
  });

  testWidgets('starts with the cards of the server', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final catalog = buildDefaultCorsairCatalog(
      customPack: CardPackManifest(
        packId: 'own',
        name: 'Example Pack',
        version: '1',
        cards: [
          CardDefinition(
            id: 'OWN-001',
            name: 'Example Card',
            type: .event,
            colors: const {.red},
            cost: 1,
          ),
        ],
      ),
    );
    final deps = CorsairDependencies(
      initialCatalog: catalog,
      catalogRepository: FakeCatalogRepository(initialCatalog: catalog),
      deckRepository: LocalDeckRepository(catalog: catalog),
      authRepository: FakePlayerAuthRepository(),
      lobbyRepository: FakeLobbyRepository.preview(),
      cardListRepository: FakeCardListRepository(),
    );
    await tester.pumpWidget(
      CorsairApp(dependencies: deps, initialLocation: '/lobby'),
    );
    // Before anything has loaded, so that a match opened by its link has them.
    final table = tester
        .element(find.byKey(const ValueKey('corsair_shell_scaffold')))
        .read<TableCubit>();
    expect(table.catalog['OWN-001']?.name, 'Example Card');
    await tester.pumpAndSettle();
    expect(table.isClosed, isFalse);
  });

  testWidgets('shows the online results once the player is signed in', (
    tester,
  ) async {
    final signingIn = Completer<void>();
    final auth = FakePlayerAuthRepository(
      session: const SessionDto(
        accountId: 'acc-1',
        email: 'captain@example.com',
        role: .member,
        idleMinutes: 60,
      ),
    )..delay = signingIn.future;
    final results = FakeResultRepository();
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(
          authRepository: auth,
          resultRepository: results,
        ),
        initialLocation: CorsairRoutes.results,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('corsair_results_empty')), findsOneWidget);
    results.onlineResults = [
      const PlayedResult(
        id: 'm',
        mode: 'ranked',
        startedAt: 1,
        deckName: 'Example Deck',
        leaderId: 'EX01-001',
        opponentLeaderId: 'EX01-001',
        wentFirst: true,
        won: true,
      ),
    ];
    signingIn.complete();
    await tester.pumpAndSettle();
    expect(find.text('Example Deck'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('corsair_results_back')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_lobby_results_button')),
      findsOneWidget,
    );
  });

  testWidgets('plays the game of the server, and no deck of another one', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final catalog = buildDefaultCorsairCatalog(customPack: lanternPack());
    // The player saved it when the server had the built-in cards.
    final storage = MemoryAppStorage();
    final old = buildStarterDeck(.green);
    await LocalDeckRepository(storage: storage).saveDeck(
      SaveDeckRequest(
        name: 'Old Deck',
        leaderId: old.leaderId,
        mainDeck: old.mainDeck,
      ),
    );
    final decks = LocalDeckRepository(catalog: catalog, storage: storage);
    for (final onlyOld in [false, true]) {
      if (onlyOld) {
        await decks.deleteDeck('starter-lanterns-lights');
        await decks.deleteDeck('starter-lanterns-shades');
      }
      await tester.pumpWidget(
        CorsairApp(
          key: ValueKey(onlyOld),
          dependencies: CorsairDependencies.offline(
            catalog: catalog,
            deckRepository: decks,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Old Deck'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('corsair_quick_solo_button')));
      await tester.pumpAndSettle();
      final table = tester
          .element(find.byType(GameTableScreen))
          .read<TableCubit>();
      expect(table.state, isA<TableActive>());
      expect(table.localReplayRecord?.p1Deck.leaderId, 'KEEPER');
      expect(table.localReplayRecord?.p2Deck.leaderId, 'WARDEN');
      await tester.tap(find.byKey(const ValueKey('corsair_back')));
      await tester.pumpAndSettle();
      // The builder lists the old one, and opens another.
      await tester.tap(find.byKey(const ValueKey('corsair_nav_decks')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final builder =
          tester
                  .element(find.byType(DeckBuilderScreen))
                  .read<DeckBuilderCubit>()
                  .state
              as DeckBuilderReady;
      expect(builder.leaderId, 'KEEPER');
      expect(builder.decks.last.name, 'Old Deck');
    }
  });

  testWidgets('a card and a deck fill the lists, which belong to an account', (
    tester,
  ) async {
    Finder key(String name) => find.byKey(ValueKey(name));
    final lists = FakeCardListRepository();
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(cardListRepository: lists),
        initialLocation: '/catalog',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_catalog_card_EX01-001'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_lists_card_owned_more'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_card_detail_close'));
    await tester.pumpAndSettle();
    expect(lists.remote.lists['EX01-001'].owned, 1);

    await tester.tap(key('corsair_nav_decks'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_decks_more_button'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_decks_missing_button'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_lists_missing_buy'));
    await tester.pumpAndSettle();
    expect(lists.remote.lists.counts.values.fold(0, (n, c) => n + c.toBuy), 50);

    await tester.tap(key('corsair_nav_catalog'));
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_catalog_lists_button'));
    await tester.pumpAndSettle();
    expect(find.text('Buy (50)'), findsOneWidget);
    await tester.tap(key('corsair_lists_back'));
    await tester.pumpAndSettle();
    expect(key('corsair_catalog_search_field'), findsOneWidget);

    // Somebody signs in, so what was shown can be another player's.
    lists.remote.lists = CardLists(const {'EX01-002': CardCounts(wanted: 2)});
    final context = tester.element(key('corsair_shell_scaffold'));
    await context.read<PlayerAuthCubit>().register(
      email: 'ana@example.com',
      password: 'long enough password',
      handle: 'Ana',
    );
    await tester.pumpAndSettle();
    expect(
      context.read<CardListsCubit>().state,
      CardListsReady(lists.remote.lists),
    );
  });

  testWidgets('importing a card pack updates shared CatalogCubit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      CorsairApp(
        dependencies: _testDependencies(),
        initialLocation: CorsairRoutes.catalog,
      ),
    );
    await tester.pumpAndSettle();

    final starter = buildStarterPackManifest();
    final customManifest = CardPackManifest(
      packId: 'ex02-custom',
      name: 'Custom Skyfleet Pack',
      version: '2.0.0',
      cards: starter.cards,
    );

    final context = tester.element(find.byType(CatalogScreen));
    await context.read<CatalogCubit>().importPackJson(
      jsonEncode(customManifest.toJson()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Custom Skyfleet Pack'), findsOneWidget);
  });

  group('Offline fallback repositories', () {
    test('degrade cleanly to local starter decks and signed-out state when '
        'backend is unreachable', () async {
      final sessionStatus = CorsairSessionStatus();
      addTearDown(sessionStatus.dispose);

      final offlineError = ApiError(
        code: .networkError,
        message: 'Could not reach the server.',
      );

      final failingAuth = FakePlayerAuthRepository()
        ..errors['loadConfig'] = [offlineError]
        ..errors['resumeSession'] = [offlineError];
      final authFallback = OfflineFallbackAuthRepository(remote: failingAuth);

      final configRes = await authFallback.loadConfig();
      expect(
        configRes.valueOrNull?.registrationMode,
        RegistrationMode.inviteOnly,
      );
      final sessionRes = await authFallback.resumeSession();
      expect(sessionRes.isOk, isTrue);
      expect(sessionRes.valueOrNull, isNull);

      final failingDecks = FakeDeckRepository(listError: offlineError);
      final localDecks = LocalDeckRepository();
      final deckFallback = OfflineFallbackDeckRepository(
        remote: failingDecks,
        local: localDecks,
        sessionStatus: sessionStatus,
      );

      // Signed out: returns all 6 starter decks locally.
      final offlineDecks = await deckFallback.listDecks();
      expect(offlineDecks.valueOrNull?.length, CardColor.values.length);

      // Signed in while server unreachable: still falls back to local starters.
      sessionStatus.accountId = 'a1';
      final fallbackDecks = await deckFallback.listDecks();
      expect(fallbackDecks.valueOrNull?.length, CardColor.values.length);

      final failingLobby = FakeLobbyRepository()
        ..listRoomsError = offlineError
        ..getQueueStatusError = offlineError
        ..listReplaysError = offlineError
        ..getLeaderboardError = offlineError
        ..listLiveMatchesError = offlineError
        ..getMyActiveMatchError = offlineError;
      final lobbyFallback = OfflineFallbackLobbyRepository(
        remote: failingLobby,
        sessionStatus: sessionStatus,
      );
      addTearDown(lobbyFallback.dispose);
      addTearDown(failingLobby.dispose);

      // Signed out: zero remote calls, returns empty offline lobby.
      sessionStatus.accountId = null;
      expect((await lobbyFallback.listRooms()).valueOrNull, isEmpty);
      expect((await lobbyFallback.listLiveMatches()).valueOrNull, isEmpty);
      expect((await lobbyFallback.getMyActiveMatch()).valueOrNull, isNull);
      expect(
        (await lobbyFallback.getLeaderboard(mode: .casual))
            .valueOrNull
            ?.entries,
        isEmpty,
      );
      expect(failingLobby.listRoomsCalls, 0);
      expect(failingLobby.listLiveMatchesCalls, 0);
      expect(failingLobby.getMyActiveMatchCalls, 0);
      expect(failingLobby.getLeaderboardCalls, 0);

      // Signed in while unreachable: falls back cleanly without crashing.
      sessionStatus.accountId = 'a1';
      expect((await lobbyFallback.listRooms()).valueOrNull, isEmpty);
      expect((await lobbyFallback.listLiveMatches()).valueOrNull, isEmpty);
      // Unlike "no match", which would take away the way back into one.
      expect(
        (await lobbyFallback.getMyActiveMatch()).errorOrNull,
        offlineError,
      );
      expect(
        (await lobbyFallback.getLeaderboard()).valueOrNull?.entries,
        isEmpty,
      );
      expect(failingLobby.listRoomsCalls, 1);
      expect(failingLobby.listLiveMatchesCalls, 1);
      expect(failingLobby.getMyActiveMatchCalls, 1);
      expect(failingLobby.getLeaderboardCalls, 1);
    });

    testWidgets(
      'Solo Setup launches Tactical bot with EX02 deck while Quick Solo stays instant',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          CorsairApp(
            dependencies: _testDependencies(
              catalogRepository: FakeCatalogRepository(
                initialCatalog: buildDefaultCorsairCatalog(),
              ),
            ),
            brightness: .light,
          ),
        );
        await tester.pumpAndSettle();

        // Quick Solo Bot launches straight to the playmat without a dialog.
        await tester.tap(
          find.byKey(const ValueKey('corsair_quick_solo_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_solo_setup_dialog')),
          findsNothing,
        );
        final tableAfterQuick = tester
            .element(find.byType(GameTableScreen))
            .read<TableCubit>();
        expect(tableAfterQuick.botDifficulty, BotDifficulty.planning);
        expect(find.text('Solo Bot'), findsWidgets);

        // Return to Lobby and open Solo Setup dialog.
        await tester.tap(find.byKey(const ValueKey('corsair_back')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('corsair_solo_setup_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_solo_setup_dialog')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('corsair_solo_setup_difficulty_tactical')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('corsair_solo_setup_opponent_deck')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          _deckRow('corsair_solo_setup_opponent_deck', 'Tidebreak Wayfarers'),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          _deckRow('corsair_solo_setup_opponent_deck', 'Tidebreak Wayfarers'),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('corsair_solo_setup_start_button')),
        );
        await tester.pumpAndSettle();

        final tableAfterSetup = tester
            .element(find.byType(GameTableScreen))
            .read<TableCubit>();
        expect(tableAfterSetup.botDifficulty, BotDifficulty.tactical);
        expect(find.text('Solo Bot (Tactical)'), findsOneWidget);
        expect(tableAfterSetup.localReplayRecord?.p2Deck.leaderId, 'EX02-001');
      },
    );

    testWidgets('Quick Solo gives the bot another deck of the player', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Two legal decks, so the bot has no choice but the one that is not
      // played: the starter deck and the player's own.
      final red = buildStarterDeck(.red);
      final catalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'only-red',
          name: 'Only Red',
          version: '1.0.0',
          cards: [
            for (final card in buildDefaultCorsairCatalog().search())
              if (card.id == red.leaderId ||
                  red.mainDeck.any((entry) => entry.cardId == card.id))
                card,
          ],
        ),
      );
      final decks = LocalDeckRepository(catalog: catalog);
      final saved = await decks.saveDeck(
        SaveDeckRequest(
          name: 'Mine',
          leaderId: red.leaderId,
          mainDeck: red.mainDeck,
        ),
      );
      await tester.pumpWidget(
        CorsairApp(
          dependencies: _testDependencies(
            catalogRepository: FakeCatalogRepository(initialCatalog: catalog),
            deckRepository: decks,
          ),
          brightness: .light,
        ),
      );
      await tester.pumpAndSettle();
      final lobby = tester
          .element(find.byType(CorsairLobbyScreen))
          .read<LobbyCubit>();
      final starterId = catalog.readyDecks.keys.single;
      for (final (played, bots) in [
        (starterId, 'Mine'),
        (saved.valueOrNull!.id, red.name),
      ]) {
        lobby.selectDeck(played);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('corsair_quick_solo_button')),
        );
        await tester.pumpAndSettle();
        final table = tester
            .element(find.byType(GameTableScreen))
            .read<TableCubit>();
        expect(table.localReplayRecord?.p2Deck.name, bots);
        expect(table.botDifficulty, BotDifficulty.planning);
        await tester.tap(find.byKey(const ValueKey('corsair_back')));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('Quick Solo never gives the bot a deck that is off', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> tap(String name) async {
        final target = find.byKey(ValueKey(name));
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final storage = MemoryAppStorage();
      await tester.pumpWidget(
        CorsairApp(
          dependencies: .offline(storage: storage),
          brightness: .light,
        ),
      );
      await tester.pumpAndSettle();
      await tap('corsair_bot_decks_button');
      await tap('corsair_bot_decks_all_off');
      await tap('corsair_bot_decks_unchanged-starter-ex02-tidebreak');
      await tap('corsair_bot_decks_picker_close');
      // By chance, it would be this one each time in 1 of 216 runs.
      for (var i = 0; i < 3; i++) {
        await tap('corsair_quick_solo_button');
        final table = tester
            .element(find.byType(GameTableScreen))
            .read<TableCubit>();
        expect(table.localReplayRecord?.p2Deck.leaderId, 'EX02-001');
        await tap('corsair_back');
      }
    });

    testWidgets('a deck that is off and was edited is known after it moves', (
      tester,
    ) async {
      final catalog = buildDefaultCorsairCatalog();
      final red = buildStarterDeck(.red);
      final storage = MemoryAppStorage();
      final decks = LocalDeckRepository(catalog: catalog);
      Future<SavedDeckDto> save(String name, {String? id}) async =>
          (await decks.saveDeck(
            SaveDeckRequest(
              id: id,
              name: name,
              leaderId: red.leaderId,
              mainDeck: red.mainDeck,
            ),
          )).valueOrNull!;
      SoloDeck own(String id, SavedDeckDto deck) =>
          SoloDeck(id: id, deck: deck.toDeckList(), isOwn: true);

      final mine = await save('Mine');
      final store = BotDeckStore(storage)
        ..turn([own(mine.id, mine)], isOn: false);
      await tester.pumpWidget(
        CorsairApp(
          dependencies: _testDependencies(
            catalogRepository: FakeCatalogRepository(initialCatalog: catalog),
            deckRepository: decks,
            storage: storage,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final edited = await save('Edited', id: mine.id);
      await tester
          .element(find.byType(CorsairLobbyScreen))
          .read<DeckBuilderCubit>()
          .load();
      await tester.pumpAndSettle();
      expect(store.offAmong([own('in the account', edited)]), isNotEmpty);
    });

    testWidgets('plays both sides with the two chosen decks', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final catalog = buildDefaultCorsairCatalog();
      await tester.pumpWidget(
        CorsairApp(
          dependencies: _testDependencies(
            catalogRepository: FakeCatalogRepository(initialCatalog: catalog),
          ),
          brightness: .light,
        ),
      );
      await tester.pumpAndSettle();
      final mode = find.byKey(const ValueKey('corsair_mode_both_sides_button'));
      await tester.ensureVisible(mode);
      await tester.tap(mode);
      await tester.pumpAndSettle();
      final green = buildStarterDeck(.green);
      await tester.tap(
        find.byKey(const ValueKey('corsair_both_setup_second_deck')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        _deckRow('corsair_both_setup_second_deck', green.name),
      );
      await tester.pumpAndSettle();
      await tester.tap(_deckRow('corsair_both_setup_second_deck', green.name));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('corsair_both_setup_start_button')),
      );
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(GameTableScreen));
      final table = page.read<TableCubit>();
      final shown = table.state as TableActive;
      expect(shown.mode, TableMode.bothSides);
      expect(shown.p2Handle, '${green.name} (${green.leaderId})');
      final record = table.localReplayRecord!;
      expect(record.p2Deck.leaderId, green.leaderId);

      // A page that is built again does not begin another match.
      tester.platformDispatcher.platformBrightnessTestValue = .dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpAndSettle();
      expect(table.localReplayRecord!.seed, record.seed);
    });

    testWidgets('watches two bots, and leaves them alone when it goes', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        CorsairApp(
          dependencies: _testDependencies(
            catalogRepository: FakeCatalogRepository(
              initialCatalog: buildDefaultCorsairCatalog(),
            ),
          ),
          brightness: .light,
        ),
      );
      await tester.pumpAndSettle();
      final mode = find.byKey(const ValueKey('corsair_mode_watch_button'));
      await tester.ensureVisible(mode);
      await tester.tap(mode);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('corsair_watch_setup_start_button')),
      );
      // The match plays by itself, so the page never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final page = tester.element(find.byType(GameTableScreen));
      final table = page.read<TableCubit>();
      final shown = table.state as TableActive;
      expect(shown.replayGoesOn, isTrue);
      expect(shown.replayStep, greaterThan(0));

      // A page that is built again does not begin another match.
      tester.platformDispatcher.platformBrightnessTestValue = .dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pump();
      final record = (table.state as TableActive).replayRecord!;
      expect(record.seed, shown.replayRecord!.seed);

      // As the browser's way back does it, without the button of the table.
      GoRouter.of(page).go(CorsairRoutes.lobby);
      await tester.pumpAndSettle();
      expect(find.byType(GameTableScreen), findsNothing);
      final left = table.state as TableActive;
      expect(left.replayPlaying, isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect((table.state as TableActive).replayStep, left.replayStep);
    });

    testWidgets('without two bots, the address of the match is the lobby', (
      tester,
    ) async {
      await tester.pumpWidget(CorsairApp(dependencies: _testDependencies()));
      await tester.pumpAndSettle();
      final page = tester.element(
        find.byKey(const ValueKey('corsair_quick_solo_button')),
      );
      GoRouter.of(page).go(CorsairRoutes.playWatch);
      await tester.pumpAndSettle();
      expect(find.byType(GameTableScreen), findsNothing);
      expect(
        find.byKey(const ValueKey('corsair_quick_solo_button')),
        findsOneWidget,
      );
    });
  });

  test('each page is a place that others can hear of', () {
    const places = {
      CorsairRoutes.lobby: PlayerPlace.lobby,
      CorsairRoutes.results: PlayerPlace.lobby,
      CorsairRoutes.deckHelper: PlayerPlace.decks,
      CorsairRoutes.cardLists: PlayerPlace.cards,
      CorsairRoutes.playSolo: PlayerPlace.solo,
      CorsairRoutes.playWatch: PlayerPlace.solo,
      CorsairRoutes.learn: PlayerPlace.other,
      CorsairRoutes.learnMatch: PlayerPlace.solo,
      CorsairRoutes.arenaOnline: PlayerPlace.arena,
      CorsairRoutes.arenaMatch: PlayerPlace.arena,
      CorsairRoutes.voyage: PlayerPlace.voyage,
      CorsairRoutes.voyageFight: PlayerPlace.voyage,
      '/match/42': PlayerPlace.table,
      '/matches': PlayerPlace.other,
      CorsairRoutes.replay: PlayerPlace.other,
      CorsairRoutes.profile: PlayerPlace.other,
      '': PlayerPlace.other,
    };
    for (final MapEntry(key: path, value: place) in places.entries) {
      expect(CorsairRoutes.placeOf(path), place, reason: path);
    }
  });

  testWidgets('the server hears where the player is, once for each place', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dependencies = CorsairDependencies.offline();
    final said =
        (dependencies.lobbyRepository as FakeLobbyRepository).saidPlaces;
    await tester.pumpWidget(CorsairApp(dependencies: dependencies));
    await tester.pumpAndSettle();
    expect(said, [PlayerPlace.lobby]);

    final page = tester.element(find.byType(CorsairLobbyScreen));
    final router = GoRouter.of(page);
    for (final path in [
      CorsairRoutes.results,
      CorsairRoutes.voyage,
      CorsairRoutes.decks,
      CorsairRoutes.lobby,
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
    }
    expect(said, <PlayerPlace>[.lobby, .voyage, .decks, .lobby]);
  });
}

/// The row of the deck called [name] in the open choice of decks. Exactly one
/// has to fit.
Finder _deckRow(String field, String name) => find.descendant(
  of: find.byKey(ValueKey('${field}_picker')),
  matching: find.text(name),
);
