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
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_match_end$name'));

/// The words are drawn twice, the first time as an outline.
Finder _title(String text) =>
    find.descendant(of: _key('_title'), matching: find.text(text)).last;

const _bot = 'TheLongestHandleOfAll';

/// What the table itself says about the end, and its buttons.
final _bar = find.byKey(const ValueKey('corsair_game_over_banner'));
final _review = find.byKey(const ValueKey('corsair_watch_local_replay'));

void main() {
  final catalog = buildStarterCatalog();
  late FakeMatchSessionRepository server;
  late TableCubit cubit;
  late int exits;

  GameState match({
    PlayerSeat? winner,
    EndReason? reason,
    bool isOver = false,
  }) {
    final match = GameEngine(catalog)
        .createMatch(
          matchId: 'online-1',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    return isOver
        ? match.copyWith(
            phase: .gameOver,
            clearPrompt: true,
            winner: winner,
            endReason: reason,
          )
        : match;
  }

  MatchSnapshotMessage snapshot(GameState state, {ViewerRole viewer = .p1}) =>
      MatchSnapshotMessage(
        state: projectGameState(state, viewer),
        p1Handle: 'Captain',
        p2Handle: _bot,
      );

  setUp(() {
    exits = 0;
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    cubit = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      reconnectDelay: (_) async {},
    );
    addTearDown(cubit.close);
  });

  TableActive table() => cubit.state as TableActive;

  Future<void> pumpTable(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    bool leaves = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: StatefulBuilder(
            builder: (_, setState) => leaves && exits > 0
                ? const SizedBox()
                : GameTableScreen(
                    onBack: () {
                      setState(() => exits++);
                      if (leaves) unawaited(cubit.reset());
                    },
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> wait(WidgetTester tester) async {
    // First the end arrives and is seen, and the time runs from then on.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> startSolo() => cubit.startSoloBot(
    playerDeck: buildStarterDeck(.red),
    botDeck: buildStarterDeck(.blue),
    seed: 7,
    playerHandle: 'Captain',
    botHandle: _bot,
  );

  for (final (size, textScale, brightness, seed) in const [
    (Size(320, 568), 1.0, Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), 2.0, Brightness.dark, 0xFF0B6E4F),
    (Size(844, 390), 1.0, Brightness.light, 0xFF0B6E4F),
    (Size(1920, 1080), 1.0, Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('says who won, at $size, text x$textScale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await startSolo();
      await pumpTable(tester, size: size, brightness: brightness, seed: seed);
      expect(_bar, findsNothing);
      await cubit.concede();
      // The table is seen first, and does not tell the end before the news.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_key(''), findsNothing);
      expect(_bar, findsNothing);
      expect(_review, findsNothing);
      await wait(tester);
      expect(_bar, findsNothing);
      expect(_review, findsNothing);
      expect(_title('You lost'), findsOneWidget);
      expect(find.text('You conceded.'), findsOneWidget);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);

      await tap(tester, '_close');
      expect(_key(''), findsNothing);
      expect(table().projectedState.isGameOver, isTrue);
      expect(exits, 0);
      expect(_bar, findsOneWidget);
      expect(_review, findsOneWidget);
      // Once is enough.
      await wait(tester);
      expect(_key(''), findsNothing);
      expect(_bar, findsOneWidget);
    });
  }

  testWidgets('fades out in its place after the table is gone', (tester) async {
    await startSolo();
    await pumpTable(tester, size: const Size(1920, 1080), leaves: true);
    await cubit.concede();
    await wait(tester);
    final before = tester.getCenter(_key(''));
    await tester.tap(_key('_exit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(tester.takeException(), isNull);
    expect(find.byType(GameTableScreen), findsNothing);
    expect(tester.getCenter(_key('')).dx, moreOrLessEquals(before.dx));
    await tester.pumpAndSettle();
    expect(_key(''), findsNothing);
  });

  testWidgets('is large, over the middle of the table', (tester) async {
    await startSolo();
    await pumpTable(tester, size: const Size(1920, 1080));
    await cubit.concede();
    await wait(tester);
    final ground = tester.getRect(
      find.byKey(const ValueKey('corsair_table_ground')),
    );
    final popup = tester.getRect(_key(''));
    expect(popup.center.dx, moreOrLessEquals(ground.center.dx, epsilon: 1));
    expect(popup.width, greaterThan(800));

    // The log is on top of the table, so nothing moves.
    await tap(tester, '_close');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    await cubit.playAgain();
    await tester.pumpAndSettle();
    await cubit.concede();
    await wait(tester);
    expect(
      find.byKey(const ValueKey('corsair_action_log_sheet')),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('corsair_table_ground'))),
      ground,
    );
    expect(tester.getRect(_key('')), popup);
  });

  testWidgets('leaves the table, or plays again', (tester) async {
    await startSolo();
    await pumpTable(tester);
    await cubit.concede();
    await wait(tester);
    await tap(tester, '_play_again');
    expect(_key(''), findsNothing);
    expect(table().isPlaying, isTrue);

    await cubit.concede();
    await wait(tester);
    expect(find.text('Return to Lobby'), findsOneWidget);
    await tap(tester, '_exit');
    expect(_key(''), findsNothing);
    expect(exits, 1);
  });

  testWidgets('closes with Escape, and Space presses nothing', (tester) async {
    await startSolo();
    await pumpTable(tester);
    await cubit.concede();
    await wait(tester);
    // Whoever has just ended their turn with it must not leave by accident.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(_key(''), findsOneWidget);
    expect(exits, 0);
    expect(_bar, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key(''), findsNothing);
    expect(_bar, findsOneWidget);
    expect(exits, 0);
  });

  testWidgets('does not come when the player was faster', (tester) async {
    await startSolo();
    await pumpTable(tester);
    await cubit.concede();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await cubit.playAgain();
    await wait(tester);
    expect(_key(''), findsNothing);

    await cubit.concede();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await cubit.openLocalReplay();
    await wait(tester);
    expect(_key(''), findsNothing);
    cubit.stepReplay(1000);
    await wait(tester);
    expect(_key(''), findsNothing);
    // The end of a replay is no news, so the table says it at once.
    expect(_bar, findsOneWidget);
  });

  testWidgets('a try leads back to where it came from', (tester) async {
    await startSolo();
    await pumpTable(tester);
    await cubit.concede();
    await cubit.openLocalReplay();
    cubit.playFromHere();
    await tester.pumpAndSettle();
    await cubit.concede();
    await wait(tester);
    expect(find.textContaining('does not count'), findsOneWidget);
    expect(_key('_exit'), findsNothing);
    expect(_bar, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_bar, findsOneWidget);
    expect(find.textContaining('Try over'), findsOneWidget);
    cubit.tryAgain();
    await tester.pumpAndSettle();
    await cubit.concede();
    await wait(tester);
    await tap(tester, '_try_again');
    expect(_bar, findsNothing);
    expect(table().isPlaying, isTrue);
    expect(table().isTry, isTrue);
    await cubit.concede();
    await wait(tester);
    await tap(tester, '_review');
    expect(table().mode, TableMode.replay);
  });

  testWidgets('a match that was over before is not told again', (tester) async {
    await cubit.joinOnlineMatch(matchId: 'online-1');
    server.emit(snapshot(match(isOver: true, winner: .p1, reason: .concede)));
    await pumpTable(tester);
    expect(_bar, findsOneWidget);
    await wait(tester);
    expect(_key(''), findsNothing);
    expect(_bar, findsOneWidget);
  });

  for (final (viewer, winner, reason, title, why) in const [
    (
      ViewerRole.p1,
      PlayerSeat.p1,
      EndReason.zeroLifeDamage,
      'You won!',
      '$_bot took damage with no Life left.',
    ),
    (
      ViewerRole.p2,
      PlayerSeat.p1,
      EndReason.deckOut,
      'You lost',
      'Your deck ran out of cards.',
    ),
    (
      ViewerRole.p1,
      PlayerSeat.p1,
      EndReason.timeLimit,
      'You won!',
      '$_bot ran out of time.',
    ),
    (
      ViewerRole.spectator,
      PlayerSeat.p1,
      EndReason.disconnectForfeit,
      'Captain won',
      '$_bot lost the connection for too long.',
    ),
    (
      ViewerRole.p1,
      PlayerSeat.p2,
      EndReason.effect,
      'You lost',
      'The effect of a card decided the match.',
    ),
    (ViewerRole.p1, null, null, "It's a draw", null),
  ]) {
    testWidgets('says to $viewer how $winner won by $reason', (tester) async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      server.emit(snapshot(match(), viewer: viewer));
      await pumpTable(tester);
      server.emit(
        snapshot(
          match(isOver: true, winner: winner, reason: reason),
          viewer: viewer,
        ),
      );
      await wait(tester);
      expect(_title(title), findsOneWidget);
      if (why != null) expect(find.text(why), findsOneWidget);
      expect(_bar, findsNothing);
      await tap(tester, '_close');
      expect(_bar, findsOneWidget);
    });
  }

  testWidgets('follows the rematch, and goes when it begins', (tester) async {
    MatchRematchMessage message({
      bool asked = false,
      bool opponentAsked = false,
      String? nextMatchId,
    }) => MatchRematchMessage(
      asked: asked,
      opponentAsked: opponentAsked,
      opponentHere: true,
      wasRated: false,
      nextMatchId: nextMatchId,
    );
    await cubit.joinOnlineMatch(matchId: 'online-1');
    server.emit(snapshot(match()));
    await pumpTable(tester);
    server
      ..emit(snapshot(match(isOver: true, winner: .p1, reason: .concede)))
      ..emit(message());
    await wait(tester);
    expect(find.text('$_bot conceded.'), findsOneWidget);

    Finder inPopup(String text) =>
        find.descendant(of: _key(''), matching: find.text(text));
    expect(inPopup('Rematch'), findsOneWidget);
    expect(find.text('Rematch'), findsOneWidget);
    server.emit(message(opponentAsked: true));
    await tester.pumpAndSettle();
    expect(inPopup('$_bot wants a rematch.'), findsOneWidget);
    expect(inPopup('Accept Rematch'), findsOneWidget);
    await tap(tester, '_rematch');
    expect(server.sentMessages.single, isA<AskForRematchMessage>());
    server.emit(message(asked: true, opponentAsked: true, nextMatchId: 'on-2'));
    await tester.pumpAndSettle();
    expect(_key('_rematch'), findsNothing);
    // Leaving the first match ends a stream, which needs real time.
    await tester.runAsync(() => cubit.joinOnlineMatch(matchId: 'on-2'));
    await tester.pump();
    await tester.pump();
    expect(_key(''), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
