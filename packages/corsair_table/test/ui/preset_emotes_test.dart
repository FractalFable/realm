import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

class _GatedSendRepository extends FakeMatchSessionRepository {
  Completer<void>? sendGate;

  @override
  Future<void> send(MatchClientMessage message) async {
    final gate = sendGate;
    sendGate = null;
    if (gate != null) {
      await gate.future;
    }
    await super.send(message);
  }
}

void main() {
  late CardCatalog catalog;
  late ProjectedGameState p1Snapshot;
  late ProjectedGameState spectatorSnapshot;

  setUp(() {
    catalog = buildStarterCatalog();
    final engine = GameEngine(catalog);
    var state = engine
        .createMatch(
          matchId: 'online-em',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 13,
        )
        .valueOrNull!;
    state = engine
        .applyAction(
          state,
          state.firstPlayer,
          const ChooseTurnOrderAction(goFirst: true),
        )
        .valueOrNull!;
    state = engine
        .applyAction(
          state,
          state.firstPlayer,
          const MulliganAction(keepHand: true),
        )
        .valueOrNull!;
    state = engine
        .applyAction(
          state,
          state.firstPlayer.opponent,
          const MulliganAction(keepHand: true),
        )
        .valueOrNull!;
    p1Snapshot = projectGameState(state, .p1);
    spectatorSnapshot = projectGameState(state, .spectator);
  });

  group('TableCubit preset emotes', () {
    test('sends emotes only when seated online and not reconnecting', () async {
      final repo = _GatedSendRepository();
      addTearDown(repo.dispose);
      final backoffGate = Completer<void>();
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        reconnectDelay: (_) => backoffGate.future,
        emoteCooldown: Duration.zero,
      );
      addTearDown(cubit.close);

      await cubit.joinOnlineMatch(matchId: 'online-em');
      repo.emit(
        MatchSnapshotMessage(
          state: spectatorSnapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      await cubit.sendEmote(.gg);
      expect(repo.sentMessages, isEmpty);

      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      await cubit.sendEmote(.nicePlay);
      expect(
        repo.sentMessages.single,
        isA<SendEmoteMessage>().having(
          (m) => m.emote,
          'emote',
          MatchEmote.nicePlay,
        ),
      );

      await pumpEventQueue();
      repo.sendError = Exception('Emote rate limited');
      await cubit.sendEmote(.oops);
      expect(
        (cubit.state as TableActive).errorBanner,
        contains('Emote rate limited'),
      );

      // Reconnecting blocks outgoing emotes.
      repo
        ..sendError = null
        ..emitDisconnect();
      await pumpEventQueue();
      expect((cubit.state as TableActive).reconnecting, isTrue);
      await cubit.sendEmote(.gg);
      expect(repo.sentMessages, hasLength(1));

      // Late send failure from match A does not leak onto match B.
      await cubit.joinOnlineMatch(matchId: 'online-em-a');
      backoffGate.complete();
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      final sendGate = Completer<void>();
      repo
        ..sendGate = sendGate
        ..sendError = Exception('Stale match A error');
      final staleSend = cubit.sendEmote(.gg);
      await cubit.joinOnlineMatch(matchId: 'online-em-b');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      sendGate.complete();
      await staleSend;
      await pumpEventQueue();
      expect((cubit.state as TableActive).errorBanner, isNull);

      await cubit.startSoloBot(playerDeck: buildStarterDeck(.red), seed: 2);
      await cubit.sendEmote(.gg);
      expect(repo.sentMessages, hasLength(1));
    });

    test(
      'auto-clears incoming emotes, preserves across resync, and respects mute',
      () async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(
          catalog: catalog,
          onlineRepository: repo,
          emoteDisplayDuration: const Duration(milliseconds: 40),
        );
        addTearDown(cubit.close);

        await cubit.joinOnlineMatch(matchId: 'online-em');
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await pumpEventQueue();

        repo.emit(
          const MatchEmoteMessage(seat: .p2, emote: .thinking, sentAtMs: 1000),
        );
        await pumpEventQueue();
        expect((cubit.state as TableActive).emotes, {
          PlayerSeat.p2: (emote: MatchEmote.thinking, sentAtMs: 1000),
        });

        // Snapshot preserves active emote while unmuted.
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).emotes[PlayerSeat.p2]?.emote,
          MatchEmote.thinking,
        );

        await Future<void>.delayed(const Duration(milliseconds: 70));
        expect((cubit.state as TableActive).emotes, isEmpty);

        // Muting clears active emote immediately and suppresses incoming ones.
        repo.emit(
          const MatchEmoteMessage(
            seat: .p2,
            emote: .wellPlayed,
            sentAtMs: 2000,
          ),
        );
        await pumpEventQueue();
        cubit.toggleMuteEmotes();
        expect((cubit.state as TableActive).emotesMuted, isTrue);
        expect((cubit.state as TableActive).emotes, isEmpty);

        repo.emit(
          const MatchEmoteMessage(seat: .p2, emote: .oops, sentAtMs: 3000),
        );
        await pumpEventQueue();
        expect((cubit.state as TableActive).emotes, isEmpty);

        // The opponent sees the viewer's own, so the viewer does, too.
        repo.emit(
          const MatchEmoteMessage(seat: .p1, emote: .wow, sentAtMs: 3500),
        );
        await pumpEventQueue();
        expect((cubit.state as TableActive).emotes.keys, [PlayerSeat.p1]);

        // Unmuting restores display of new emotes, next to those of the viewer.
        cubit.toggleMuteEmotes();
        repo.emit(
          const MatchEmoteMessage(seat: .p2, emote: .gg, sentAtMs: 4000),
        );
        await pumpEventQueue();
        expect(
          (cubit.state as TableActive).emotes.map(
            (k, v) => MapEntry(k, v.emote),
          ),
          {PlayerSeat.p1: MatchEmote.wow, PlayerSeat.p2: MatchEmote.gg},
        );
      },
    );

    testWidgets('waits between two, counted from when the server had it', (
      tester,
    ) async {
      final repo = FakeMatchSessionRepository();
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      await cubit.joinOnlineMatch(matchId: 'online-em');
      final snapshot = MatchSnapshotMessage(
        state: p1Snapshot,
        p1Handle: 'Captain',
        p2Handle: 'Rival',
      );
      repo.emit(snapshot);
      await tester.pump();
      bool waits() => (cubit.state as TableActive).emoteCoolingDown;

      await cubit.sendEmote(.hello);
      await cubit.sendEmote(.wow);
      expect(repo.sentMessages, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      repo
        ..emit(const MatchEmoteMessage(seat: .p1, emote: .hello, sentAtMs: 1))
        ..emit(snapshot);
      await tester.pump();
      await tester.pump(MatchEmote.cooldown - const Duration(seconds: 1));
      expect(waits(), isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(waits(), isFalse);

      // What was not sent does not count.
      repo.sendError = Exception('gone');
      await cubit.sendEmote(.wow);
      expect(waits(), isFalse);
      addTearDown(cubit.close);
      addTearDown(repo.dispose);
    });

    testWidgets('the bot answers, but not after the match was left', (
      tester,
    ) async {
      final cubit = TableCubit(catalog: catalog);
      Future<void> start() =>
          cubit.startSoloBot(playerDeck: buildStarterDeck(.red), seed: 2);
      Map<PlayerSeat, MatchEmote> shown() => {
        for (final MapEntry(:key, :value)
            in (cubit.state as TableActive).emotes.entries)
          key: value.emote,
      };
      await start();
      await cubit.sendEmote(.nicePlay);
      expect(shown(), {PlayerSeat.p1: MatchEmote.nicePlay});
      await tester.pump(cubit.botEmoteDelay);
      expect(shown(), {
        PlayerSeat.p1: MatchEmote.nicePlay,
        PlayerSeat.p2: MatchEmote.thanks,
      });
      await tester.pump(cubit.emoteDisplayDuration);
      expect(shown(), isEmpty);

      // It has no answer to this one.
      await cubit.sendEmote(.oops);
      await tester.pump(cubit.botEmoteDelay);
      expect(shown(), {PlayerSeat.p1: MatchEmote.oops});
      await tester.pump(MatchEmote.cooldown);

      await cubit.sendEmote(.hello);
      await start();
      expect((cubit.state as TableActive).emoteCoolingDown, isFalse);
      await tester.pump(cubit.botEmoteDelay);
      expect(shown(), isEmpty);

      // Nobody is there to read them.
      await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
      await cubit.sendEmote(.hello);
      expect(shown(), isEmpty);
      addTearDown(cubit.close);
    });
  });

  group('GameTableScreen preset emotes UI', () {
    for (final (label, brightness, seed, disableAnimations) in [
      ('light burgundy', Brightness.light, 0xFF6B2D5C, false),
      ('dark emerald reduced motion', Brightness.dark, 0xFF0B6E4F, true),
    ]) {
      testWidgets(
        'picker, semantics, floating pill, auto-clear, and mute ($label)',
        (tester) async {
          final semHandle = tester.ensureSemantics();
          try {
            final repo = FakeMatchSessionRepository();
            addTearDown(repo.dispose);
            final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
            addTearDown(cubit.close);

            await cubit.joinOnlineMatch(matchId: 'online-em');
            repo.emit(
              MatchSnapshotMessage(
                state: p1Snapshot,
                p1Handle: 'Captain',
                p2Handle: 'Rival',
              ),
            );
            await Future<void>.microtask(() {});

            await tester.binding.setSurfaceSize(const Size(1280, 800));
            addTearDown(() => tester.binding.setSurfaceSize(null));
            await tester.pumpWidget(
              RealmApp(
                title: 'Example Realm',
                branding: VenueBranding(
                  name: 'Example Venue',
                  primaryColorArgb: seed,
                ),
                brightness: brightness,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(1280, 800),
                    disableAnimations: disableAnimations,
                  ),
                  child: BlocProvider.value(
                    value: cubit,
                    child: const GameTableScreen(),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final pickerFinder = find.byKey(
              const ValueKey('corsair_emote_picker_button'),
            );
            final muteFinder = find.byKey(
              const ValueKey('corsair_mute_emotes_button'),
            );
            expect(pickerFinder, findsOneWidget);
            await tester.tap(find.byKey(const ValueKey('corsair_table_menu')));
            await tester.pumpAndSettle();
            expect(muteFinder, findsOneWidget);
            expect(
              find.byWidgetPredicate(
                (w) =>
                    w is Semantics &&
                    w.properties.identifier == 'corsair_emote_picker_button',
              ),
              findsOneWidget,
            );
            expect(
              find.byWidgetPredicate(
                (w) =>
                    w is Semantics &&
                    w.properties.identifier == 'corsair_mute_emotes_button',
              ),
              findsOneWidget,
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();

            // Send an emote from picker.
            await tester.tap(pickerFinder);
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('corsair_emote_option_nicePlay')),
            );
            await tester.pumpAndSettle();
            expect(
              repo.sentMessages.single,
              isA<SendEmoteMessage>().having(
                (m) => m.emote,
                'emote',
                MatchEmote.nicePlay,
              ),
            );
            // The button waits, and the keyboard still works on the table.
            expect(
              tester
                  .widget<RealmMenuButton<MatchEmote>>(pickerFinder)
                  .onSelected,
              isNull,
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
            await tester.pumpAndSettle();
            expect(find.byType(ActionLogSheet), findsOneWidget);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
            await tester.pumpAndSettle();
            expect(find.byType(ActionLogSheet), findsNothing);

            // Incoming emote renders speech bubble on the sender's side and clears after ~3s.
            repo.emit(
              const MatchEmoteMessage(
                seat: .p2,
                emote: .thinking,
                sentAtMs: 5000,
              ),
            );
            await tester.pump();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(
              find.byKey(const ValueKey('corsair_emote_pill_p2')),
              findsOneWidget,
            );
            expect(find.text('Thinking…'), findsOneWidget);

            // Rapid consecutive emotes yield a single pill without duplicate keys.
            repo.emit(
              const MatchEmoteMessage(
                seat: .p2,
                emote: .nicePlay,
                sentAtMs: 5500,
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            expect(
              find.byKey(const ValueKey('corsair_emote_pill_p2')),
              findsOneWidget,
            );
            expect(find.text('Nice play!'), findsOneWidget);

            await tester.pump(const Duration(seconds: 3));
            await tester.pump(const Duration(milliseconds: 250));
            expect(
              find.byKey(const ValueKey('corsair_emote_pill_p2')),
              findsNothing,
            );

            // Mute clears active pill immediately and suppresses future ones.
            repo.emit(
              const MatchEmoteMessage(seat: .p2, emote: .gg, sentAtMs: 6000),
            );
            await tester.pump();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));
            expect(find.text('Good game!'), findsOneWidget);
            expect(find.bySemanticsLabel('Rival: Good game!'), findsOneWidget);

            await tester.tap(find.byKey(const ValueKey('corsair_table_menu')));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));
            await tester.tap(muteFinder);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));
            expect(find.text('Good game!'), findsNothing);

            repo.emit(
              const MatchEmoteMessage(seat: .p2, emote: .oops, sentAtMs: 7000),
            );
            await tester.pump();
            await tester.pump();
            expect(find.text('Oops!'), findsNothing);

            // Spectator sees mute button but not emote picker.
            repo.emit(
              MatchSnapshotMessage(
                state: spectatorSnapshot,
                p1Handle: 'Captain',
                p2Handle: 'Rival',
              ),
            );
            await tester.pump();
            await tester.pump();
            expect(pickerFinder, findsNothing);
            await tester.tap(find.byKey(const ValueKey('corsair_table_menu')));
            await tester.pumpAndSettle();
            expect(muteFinder, findsOneWidget);
          } finally {
            semHandle.dispose();
          }
        },
      );
    }

    testWidgets('disables emote picker while reconnecting and fits 390x844', (
      tester,
    ) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final backoffGate = Completer<void>();
      final cubit = TableCubit(
        catalog: catalog,
        onlineRepository: repo,
        reconnectDelay: (_) => backoffGate.future,
      );
      addTearDown(cubit.close);

      await cubit.joinOnlineMatch(matchId: 'online-em-compact');
      repo.emit(
        MatchSnapshotMessage(
          state: p1Snapshot,
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await Future<void>.microtask(() {});

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('corsair_back')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_emote_picker_button')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('corsair_table_menu')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('corsair_mute_emotes_button')),
      );
      await tester.pumpAndSettle();
      expect((cubit.state as TableActive).emotesMuted, isTrue);

      repo.emitDisconnect();
      await tester.pump();
      await tester.pump();
      final picker = tester.widget<RealmMenuButton<MatchEmote>>(
        find.byKey(const ValueKey('corsair_emote_picker_button')),
      );
      expect(picker.onSelected, isNull);
      expect(tester.takeException(), isNull);
    });

    for (final (size, textScale) in const [
      (Size(320, 640), 2.0),
      (Size(390, 844), 2.0),
      (Size(844, 390), 1.0),
      (Size(1280, 800), 2.0),
    ]) {
      testWidgets('both bubbles fit at $size with text x$textScale', (
        tester,
      ) async {
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);
        await cubit.joinOnlineMatch(matchId: 'online-em');
        repo.emit(
          MatchSnapshotMessage(
            state: p1Snapshot,
            p1Handle: 'Captain',
            p2Handle: 'Rival',
          ),
        );
        await tester.pump();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: VenueBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF6B2D5C,
            ),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
              ),
              child: BlocProvider.value(
                value: cubit,
                child: const GameTableScreen(),
              ),
            ),
          ),
        );
        repo
          ..emit(
            const MatchEmoteMessage(seat: .p1, emote: .wellPlayed, sentAtMs: 1),
          )
          ..emit(
            const MatchEmoteMessage(seat: .p2, emote: .goodLuck, sentAtMs: 2),
          );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final own = tester.getRect(
          find.byKey(const ValueKey('corsair_emote_pill_p1')),
        );
        final theirs = tester.getRect(
          find.byKey(const ValueKey('corsair_emote_pill_p2')),
        );
        expect(theirs.bottom, lessThanOrEqualTo(own.top));
        expect(own.left, greaterThanOrEqualTo(0));
        expect(own.right, lessThanOrEqualTo(size.width));
        expect(own.bottom, lessThanOrEqualTo(size.height));
        expect(theirs.top, greaterThanOrEqualTo(0));
        await tester.pump(MatchEmote.cooldown);
        await tester.pump(const Duration(milliseconds: 300));
      });
    }
  });
}
