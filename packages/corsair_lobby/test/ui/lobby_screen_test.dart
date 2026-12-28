import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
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
Future<void> loadRealmFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

void main() {
  final fixedNow = DateTime.utc(2026, 6, 1, 12);

  List<SavedDeckDto> sampleDecks() {
    final red = buildStarterDeck(.red);
    final blue = buildStarterDeck(.blue);
    return [
      SavedDeckDto(
        id: 'deck-red',
        name: red.name,
        leaderId: red.leaderId,
        mainDeck: red.mainDeck,
        isValid: true,
        updatedAt: fixedNow,
      ),
      SavedDeckDto(
        id: 'deck-blue',
        name: blue.name,
        leaderId: blue.leaderId,
        mainDeck: blue.mainDeck,
        isValid: true,
        updatedAt: fixedNow,
      ),
      SavedDeckDto(
        id: 'deck-draft',
        name: 'Incomplete Draft',
        leaderId: red.leaderId,
        mainDeck: const [],
        isValid: false,
        updatedAt: fixedNow,
      ),
    ];
  }

  Future<void> pumpLobby(
    WidgetTester tester, {
    required LobbyCubit cubit,
    required List<SavedDeckDto> decks,
    void Function(String matchId)? onOpenMatch,
    void Function(MatchReplayResponse replay)? onOpenReplay,
    VoidCallback? onOpenDeckBuilder,
    void Function(SavedDeckDto? deck)? onPlaySolo,
    void Function(SavedDeckDto? deck)? onPlayGoldfish,
    VoidCallback? onOpenSignIn,
    VoidCallback? onOpenResults,
    LobbyAccess access = .signedIn,
    Brightness brightness = .light,
    int seedColorArgb = 0xFF0E6BA8,
    Size viewport = const Size(1280, 900),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Arena',
          primaryColorArgb: seedColorArgb,
        ),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider<LobbyCubit>.value(
            value: cubit,
            child: CorsairLobbyScreen(
              availableDecks: decks,
              onOpenMatch: onOpenMatch ?? (_) {},
              onOpenReplay: onOpenReplay ?? (_) {},
              onOpenDeckBuilder: onOpenDeckBuilder,
              onPlaySolo: onPlaySolo,
              onSoloSetup: onPlaySolo,
              onPlayGoldfish: onPlayGoldfish ?? onPlaySolo,
              onOpenSignIn: onOpenSignIn,
              onOpenResults: onOpenResults,
              access: access,
              catalog: buildDefaultCorsairCatalog(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('CorsairLobbyScreen theming & responsive layout', () {
    const cases = <(String, Brightness, int, Size, String)>[
      (
        'light ocean seed compact',
        .light,
        0xFF0E6BA8,
        Size(390, 844),
        'corsair_lobby_compact_layout',
      ),
      (
        'dark ocean seed expanded',
        .dark,
        0xFF0E6BA8,
        Size(1280, 900),
        'corsair_lobby_expanded_layout',
      ),
      (
        'light crimson seed expanded',
        .light,
        0xFF8B2635,
        Size(1280, 900),
        'corsair_lobby_expanded_layout',
      ),
      (
        'dark crimson seed compact',
        .dark,
        0xFF8B2635,
        Size(390, 844),
        'corsair_lobby_compact_layout',
      ),
    ];

    for (final (label, brightness, seed, size, expectedLayoutKey) in cases) {
      testWidgets('renders cleanly in $label without overflow', (tester) async {
        final repo = FakeLobbyRepository.preview(clock: () => fixedNow);
        final cubit = LobbyCubit(repo);
        addTearDown(() async {
          await cubit.close();
          await repo.dispose();
        });
        await cubit.load();

        await pumpLobby(
          tester,
          cubit: cubit,
          decks: sampleDecks(),
          onOpenDeckBuilder: () {},
          onPlaySolo: (_) {},
          brightness: brightness,
          seedColorArgb: seed,
          viewport: size,
        );

        expect(find.byKey(ValueKey(expectedLayoutKey)), findsOneWidget);
        expect(find.text('Multiplayer Lobby'), findsOneWidget);
        expect(find.text('Online'), findsOneWidget);
        expect(find.text('Rooms'), findsOneWidget);
        expect(find.text('Live Matches'), findsOneWidget);
        expect(find.text('Leaderboard'), findsOneWidget);
        expect(find.text('Recent Replays'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('CorsairLobbyScreen interactions', () {
    late FakeLobbyRepository repo;
    late LobbyCubit cubit;

    setUp(() {
      repo = FakeLobbyRepository.preview(clock: () => fixedNow);
      cubit = LobbyCubit(repo);
    });

    tearDown(() async {
      await cubit.close();
      await repo.dispose();
    });

    testWidgets('shows loading then failure and recovers on Retry', (
      tester,
    ) async {
      repo.listRoomsError = ApiError(
        code: .networkError,
        message: 'Lobby offline.',
      );

      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Arena',
            primaryColorArgb: 0xFF0E6BA8,
          ),
          home: RealmPage(
            child: BlocProvider<LobbyCubit>.value(
              value: cubit,
              child: CorsairLobbyScreen(
                availableDecks: sampleDecks(),
                onOpenMatch: (_) {},
                onOpenReplay: (_) {},
                catalog: buildDefaultCorsairCatalog(),
              ),
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('corsair_lobby_loading')),
        findsOneWidget,
      );

      await cubit.load();
      await tester.pumpAndSettle();
      expect(find.text('Lobby offline.'), findsOneWidget);

      repo.listRoomsError = null;
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_retry_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Multiplayer Lobby'), findsOneWidget);
      expect(find.text('Open Sea Skirmish'), findsOneWidget);
    });

    testWidgets(
      'shows no-valid-deck warning with Deck Builder link and disables play',
      (tester) async {
        await cubit.load();
        var openedDeckBuilder = false;
        var playedSolo = false;

        await pumpLobby(
          tester,
          cubit: cubit,
          decks: [
            SavedDeckDto(
              id: 'deck-draft',
              name: 'Draft Deck',
              leaderId: 'EX01-001',
              mainDeck: const [],
              isValid: false,
              updatedAt: fixedNow,
            ),
          ],
          onOpenDeckBuilder: () => openedDeckBuilder = true,
          onPlaySolo: (deck) => playedSolo = deck == null,
        );

        expect(
          find.byKey(const ValueKey('corsair_lobby_no_valid_deck')),
          findsOneWidget,
        );
        expect(
          find.textContaining('build a legal deck of 50 cards'),
          findsOneWidget,
        );
        final enqueueButton = tester.widget<RealmButton>(
          find.byKey(const ValueKey('corsair_lobby_enqueue_button')),
        );
        expect(enqueueButton.onPressed, isNull);

        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_deck_builder_button')),
        );
        expect(openedDeckBuilder, isTrue);

        await tester.tap(
          find.byKey(const ValueKey('corsair_quick_solo_button')),
        );
        expect(playedSolo, isTrue);
      },
    );

    testWidgets(
      'matchmaking toggles Ranked, enqueues, cancels, and auto-opens on match',
      (tester) async {
        await cubit.load();
        final openedMatches = <String>[];

        await pumpLobby(
          tester,
          cubit: cubit,
          decks: sampleDecks(),
          onOpenMatch: openedMatches.add,
        );

        // Toggle Casual -> Ranked.
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('corsair_lobby_queue_mode')),
            matching: find.text('Ranked'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Find Ranked Match'), findsOneWidget);

        // Enqueue (Searching indicator animates indefinitely, so pump once).
        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_enqueue_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byKey(const ValueKey('corsair_lobby_searching_status')),
          findsOneWidget,
        );
        expect(find.text('Searching for a Ranked opponent...'), findsOneWidget);

        // Cancel.
        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_cancel_queue_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_lobby_enqueue_button')),
          findsOneWidget,
        );

        // Enqueue again and receive matchmaking_updated with matchedMatchId.
        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_enqueue_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        repo
          ..queueStatus = const MatchmakingStatusDto(
            inQueue: false,
            mode: .ranked,
            matchedMatchId: 'match-paired-77',
          )
          ..emitLiveEvent(CorsairLiveEvents.matchmakingUpdated);
        await tester.pumpAndSettle();

        expect(openedMatches, ['match-paired-77']);
      },
    );

    testWidgets('creates a room via dialog and allows host to leave it', (
      tester,
    ) async {
      await cubit.load();

      await pumpLobby(tester, cubit: cubit, decks: sampleDecks());

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_create_room_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_lobby_create_dialog')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('corsair_lobby_room_title_field')),
        'Private Sparring',
      );
      await tester.tap(find.text('Private'));
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_allow_spectators_switch')),
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_create_confirm_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Private Sparring'), findsOneWidget);
      final hostedId = cubit.hostedRoomId!;
      expect(
        find.byKey(ValueKey('corsair_lobby_leave_room_$hostedId')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(ValueKey('corsair_lobby_leave_room_$hostedId')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Private Sparring'), findsNothing);
    });

    testWidgets('joins a room by 6-char code and spectates active room', (
      tester,
    ) async {
      await cubit.load();
      final openedMatches = <String>[];

      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onOpenMatch: openedMatches.add,
      );

      // Spectate active room from preview seed.
      await tester.tap(
        find.byKey(
          const ValueKey('corsair_lobby_spectate_room_room-preview-2'),
        ),
      );
      await tester.pumpAndSettle();
      expect(openedMatches, ['match-live-2']);

      // Join waiting room by 6-char code.
      await tester.enterText(
        find.byKey(const ValueKey('corsair_lobby_code_field')),
        'harbor',
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_join_code_button')),
      );
      await tester.pumpAndSettle();
      expect(openedMatches, ['match-live-2', 'match-room-preview-1']);
    });

    testWidgets('shows replay details and triggers onOpenReplay on tap', (
      tester,
    ) async {
      await cubit.load();
      final openedReplays = <MatchReplayResponse>[];

      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onOpenReplay: openedReplays.add,
      );

      expect(find.text('Captain vs Quartermaster'), findsOneWidget);
      expect(
        find.text('Winner: Captain · Zero Life · 18 actions'),
        findsOneWidget,
      );

      final watchButton = find.byKey(
        const ValueKey('corsair_lobby_watch_replay_match-preview-1'),
      );
      await tester.ensureVisible(watchButton);
      await tester.pumpAndSettle();
      await tester.tap(watchButton);
      await tester.pumpAndSettle();

      expect(openedReplays, hasLength(1));
      expect(openedReplays.single.summary.matchId, 'match-preview-1');
    });

    testWidgets('displays dismissible error banner on failed room join', (
      tester,
    ) async {
      await cubit.load();

      await pumpLobby(tester, cubit: cubit, decks: sampleDecks());

      await tester.enterText(
        find.byKey(const ValueKey('corsair_lobby_code_field')),
        'NOPE99',
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_join_code_button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('corsair_lobby_error_banner')),
        findsOneWidget,
      );
      expect(
        find.textContaining('No waiting room found for code NOPE99'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_lobby_dismiss_error_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_lobby_error_banner')),
        findsNothing,
      );
    });

    testWidgets(
      'rejoin banner appears when activeMatch is set and navigates to match',
      (tester) async {
        final openedMatches = <String>[];
        repo.activeMatch = ActiveMatchSummaryDto(
          matchId: 'match-active-9',
          seat: .p2,
          mode: 'casual',
          opponentHandle: 'Quartermaster',
          startedAt: fixedNow.subtract(const Duration(minutes: 3)),
        );
        await cubit.load();

        await pumpLobby(
          tester,
          cubit: cubit,
          decks: sampleDecks(),
          onOpenMatch: openedMatches.add,
        );

        expect(
          find.byKey(const ValueKey('corsair_lobby_rejoin_banner')),
          findsOneWidget,
        );
        expect(find.text('vs Quartermaster · Casual · Seat 2'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_rejoin_match_button')),
        );
        await tester.pumpAndSettle();
        expect(openedMatches, ['match-active-9']);
      },
    );

    testWidgets(
      'live matches section lists spectatable games and handles empty state',
      (tester) async {
        final openedMatches = <String>[];
        await cubit.load();

        await pumpLobby(
          tester,
          cubit: cubit,
          decks: sampleDecks(),
          onOpenMatch: openedMatches.add,
        );

        expect(
          find.byKey(const ValueKey('corsair_lobby_live_match_match-live-2')),
          findsOneWidget,
        );
        final spectate = find.byKey(
          const ValueKey('corsair_lobby_spectate_live_match-live-2'),
        );
        await tester.ensureVisible(spectate);
        await tester.pumpAndSettle();
        await tester.tap(spectate);
        await tester.pumpAndSettle();
        expect(openedMatches, ['match-live-2']);

        // Refresh with zero live matches -> clean empty state.
        repo.setLiveMatches([]);
        await cubit.load();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_lobby_live_matches_empty')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'leaderboard toggles between Ranked and Casual and renders empty fallback',
      (tester) async {
        await cubit.load();
        await pumpLobby(tester, cubit: cubit, decks: sampleDecks());

        expect(find.text('#1'), findsOneWidget);
        expect(find.text('1540 MMR'), findsOneWidget);
        expect(find.text('12W–4L'), findsOneWidget);

        final callsBeforeNoOp = repo.getLeaderboardCalls;
        await tester.tap(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_ranked')),
        );
        await tester.pumpAndSettle();
        expect(repo.getLeaderboardCalls, callsBeforeNoOp);

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('corsair_lobby_leaderboard_mode')),
            matching: find.text('Casual'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('FirstMate'), findsOneWidget);
        expect(find.text('1280 MMR'), findsOneWidget);
        expect(find.text('6W–3L'), findsOneWidget);

        repo.setLeaderboard(.casual, []);
        await cubit.loadLeaderboard(.casual);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_empty')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'leaderboard loading state shows one spinner and live mode trims blanks',
      (tester) async {
        final slowRepo = _PausableLeaderboardRepository()
          ..setLiveMatches([
            LiveMatchSummaryDto(
              matchId: 'match-ws-mode',
              mode: '   ',
              p1Handle: 'Helmsman',
              p2Handle: 'Lookout',
              actionCount: 1,
              startedAt: fixedNow,
            ),
          ])
          ..setLeaderboard(.ranked, const [
            LeaderboardEntryDto(
              rank: 1000,
              accountId: 'acct-1000',
              handle: 'LongHorizonVoyager',
              avatarSeed: 7,
              mmr: 990,
              wins: 1,
              losses: 9,
            ),
          ]);
        final slowCubit = LobbyCubit(slowRepo);
        addTearDown(() async {
          await slowCubit.close();
          await slowRepo.dispose();
        });
        await slowCubit.load();
        await pumpLobby(tester, cubit: slowCubit, decks: sampleDecks());

        expect(find.text('Match · 1 action'), findsOneWidget);
        expect(find.text('#1000'), findsOneWidget);

        // Hold the Casual refresh in flight so modeChanged clears entries.
        final pendingCasual = Completer<ApiResult<LeaderboardResponse>>();
        slowRepo.nextLeaderboard = pendingCasual;
        final switching = slowCubit.loadLeaderboard(.casual);
        expect((slowCubit.state as LobbyReady).leaderboardLoading, isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_loading')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_lobby_leaderboard_spinner')),
          findsNothing,
        );
        pendingCasual.complete(
          Ok(LeaderboardResponse(mode: .casual, entries: const [])),
        );
        await switching;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('names the deck and plays with the chosen one', (tester) async {
      await cubit.load();
      final played = <String?>[];
      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onPlaySolo: (deck) => played.add(deck?.id),
      );
      final select = find.byKey(const ValueKey('corsair_lobby_deck_dropdown'));
      Finder inSelect(String text) =>
          find.descendant(of: select, matching: find.textContaining(text));
      expect(
        inSelect('Captain Vael, Crimson Vanguard (EX01-001) • Red'),
        findsOneWidget,
      );

      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(buildStarterDeck(.blue).name));
      await tester.pumpAndSettle();
      expect(inSelect('• Blue'), findsOneWidget);
      for (final button in ['quick_solo', 'solo_setup', 'quick_goldfish']) {
        await tester.tap(find.byKey(ValueKey('corsair_${button}_button')));
      }
      expect(played, ['deck-blue', 'deck-blue', 'deck-blue']);
    });

    testWidgets('signed out, there is one way to sign in and no dead control', (
      tester,
    ) async {
      await cubit.load();
      var asked = 0;
      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onPlaySolo: (_) {},
        access: .signedOut,
        onOpenSignIn: () => asked++,
        viewport: const Size(390, 844),
      );
      expect(find.textContaining('needs an account'), findsOneWidget);
      for (final gone in [
        'enqueue_button',
        'create_room_button',
        'code_field',
        'join_code_button',
        'refresh_button',
      ]) {
        expect(find.byKey(ValueKey('corsair_lobby_$gone')), findsNothing);
      }
      final signIn = find.byKey(const ValueKey('corsair_lobby_sign_in_button'));
      expect(signIn.hitTestable(), findsOneWidget);
      await tester.tap(signIn);
      expect(asked, 1);
      expect(
        find.byKey(const ValueKey('corsair_quick_solo_button')).hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets('while the session is checked, only solo play is offered', (
      tester,
    ) async {
      await cubit.load();
      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onPlaySolo: (_) {},
        access: .checking,
      );
      Finder key(String name) => find.byKey(ValueKey('corsair_$name'));
      expect(key('quick_solo_button'), findsOneWidget);
      expect(key('lobby_enqueue_button'), findsNothing);
      expect(key('lobby_sign_in_button'), findsNothing);
    });

    testWidgets('solo play stays when the lobby cannot load', (tester) async {
      repo.listRoomsError = ApiError(code: .networkError, message: 'Offline.');
      await cubit.load();
      var played = false;
      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onPlaySolo: (_) => played = true,
      );
      expect(find.text('Offline.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('corsair_quick_solo_button')));
      expect(played, isTrue);
    });

    testWidgets('leads to the win rates once there are some', (tester) async {
      await cubit.load();
      const button = ValueKey('corsair_lobby_results_button');
      await pumpLobby(tester, cubit: cubit, decks: sampleDecks());
      expect(find.byKey(button), findsNothing);
      var opened = 0;
      await pumpLobby(
        tester,
        cubit: cubit,
        decks: sampleDecks(),
        onOpenResults: () => opened++,
      );
      await tester.tap(find.byKey(button));
      expect(opened, 1);
    });

    for (final access in LobbyAccess.values) {
      for (final (size, scale) in const [
        (Size(667, 375), 1.0),
        (Size(320, 568), 2.0),
        (Size(667, 375), 2.0),
        (Size(1280, 800), 2.0),
      ]) {
        testWidgets('${access.name} fits $size with text x$scale', (
          tester,
        ) async {
          await tester.runAsync(loadRealmFonts);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await cubit.load();
          await pumpLobby(
            tester,
            cubit: cubit,
            decks: sampleDecks(),
            onOpenDeckBuilder: () {},
            onOpenResults: () {},
            onPlaySolo: (_) {},
            access: access,
            viewport: size,
          );
          expect(tester.takeException(), isNull);
          expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        });
      }
    }

    testWidgets('satisfies Flutter accessibility guidelines', (tester) async {
      repo.activeMatch = ActiveMatchSummaryDto(
        matchId: 'match-a11y-1',
        seat: .p1,
        mode: 'ranked',
        opponentHandle: 'Helmsman',
        startedAt: fixedNow.subtract(const Duration(minutes: 2)),
      );
      await cubit.load();
      final handle = tester.ensureSemantics();
      try {
        await pumpLobby(
          tester,
          cubit: cubit,
          decks: sampleDecks(),
          onOpenDeckBuilder: () {},
          onPlaySolo: (_) {},
        );

        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        handle.dispose();
      }
    });
  });
}

final class _PausableLeaderboardRepository extends FakeLobbyRepository {
  Completer<ApiResult<LeaderboardResponse>>? nextLeaderboard;

  @override
  Future<ApiResult<LeaderboardResponse>> getLeaderboard({
    QueueMode mode = .ranked,
    int limit = 25,
  }) {
    final completer = nextLeaderboard;
    if (completer != null) {
      nextLeaderboard = null;
      return completer.future;
    }
    return super.getLeaderboard(mode: mode, limit: limit);
  }
}
