import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// Whoever plays without an account is called "You", which is no name to put in
/// a sentence.
void main() {
  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  Future<void> show(WidgetTester tester, TableCubit cubit) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The words of a new turn, in the middle of the boards.
  String? announced(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .where((text) => text.style?.foreground?.style == .stroke)
      .firstOrNull
      ?.data;

  /// Waits until a new turn is announced: for the news, and for the places.
  Future<void> announce(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Iterable<String> texts(WidgetTester tester) => tester
      .widgetList<RichText>(find.byType(RichText))
      .map((text) => text.text.toPlainText());

  /// The replay of a match against the bot, from its beginning.
  Future<TableCubit> replay({String name = 'You'}) async {
    final cubit = TableCubit(catalog: buildDefaultCorsairCatalog());
    addTearDown(cubit.close);
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildStarterDeck(.blue),
      playerHandle: name,
    );
    for (var i = 0; i < 60 && table(cubit).projectedState.turnNumber < 7; i++) {
      final prompt = table(cubit).projectedState.pendingPrompt;
      if (prompt case VisiblePrompt(prompt: ChooseTurnOrderPrompt())) {
        await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      } else if (prompt case VisiblePrompt(prompt: MulliganPrompt())) {
        await cubit.submitAction(const MulliganAction(keepHand: true));
      } else if (table(cubit).isViewerMainPhase) {
        await cubit.endTurn();
      } else if (table(cubit).isViewerDefending) {
        // The cards that are put down for a Counter are trashed.
        final counter = table(cubit).legalHints?.counterHandIds.firstOrNull;
        if (counter != null) {
          await cubit.submitAction(
            PlayCounterCardAction(handInstanceId: counter),
          );
        }
        await cubit.submitAction(const PassCounterStepAction());
      } else {
        break;
      }
    }
    await cubit.concede();
    await cubit.loadPlayedMatch(cubit.matchLog()!);
    return cubit;
  }

  // Also whoever has an account is "you" there, whichever side is seen.
  for (final (viewer, name) in [
    for (final viewer in ViewerRole.values) (viewer, 'You'),
    (ViewerRole.p2, 'Ana'),
  ]) {
    testWidgets('a replay of $name says "your turn", seen as ${viewer.name}', (
      tester,
    ) async {
      final cubit = await replay(name: name);
      cubit.setReplayViewer(viewer);
      await show(tester, cubit);
      final seen = <String>{};
      for (var i = 0; i < 4; i++) {
        final before = table(cubit).projectedState.turnNumber;
        cubit.stepReplayTurn();
        final ProjectedGameState(
          :turnNumber,
          :activePlayer,
          :isGameOver,
        ) = table(cubit)
            .projectedState;
        if (isGameOver) break;
        await announce(tester);
        final words = activePlayer == .p1 ? 'Your turn' : "Solo Bot's turn";
        // Many steps at once are not shown.
        expect(announced(tester), anyOf(isNull, words));
        if (announced(tester) case final text?) seen.add(text);
        await tester.pumpAndSettle();
        expect(find.text(words), findsOneWidget);
        expect(turnNumber, greaterThan(before));
      }
      // One step at a time, which is what announces a turn.
      cubit.seekReplay(0);
      await tester.pumpAndSettle();
      for (var i = 1; i < table(cubit).replayTotalSteps!; i++) {
        cubit.seekReplay(i);
        await announce(tester);
        if (announced(tester) case final text?) seen.add(text);
        expect(texts(tester), everyElement(isNot(contains("You's"))));
        expect(texts(tester), everyElement(isNot(contains('for You'))));
        await tester.pumpAndSettle();
      }
      expect(seen, {'Your turn', "Solo Bot's turn"});
    });
  }

  testWidgets('the trash of the player is "your" trash', (tester) async {
    final cubit = await replay();
    await show(tester, cubit);
    for (var i = 0; table(cubit).projectedState.p1.trash.isEmpty; i++) {
      cubit.seekReplay(i);
    }
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_trash_p1'));
    await tester.pumpAndSettle();
    expect(texts(tester), contains(startsWith('Your Trash (')));
  });

  testWidgets('nobody who watches two bots is one of them', (tester) async {
    final cubit = TableCubit(catalog: buildDefaultCorsairCatalog());
    addTearDown(cubit.close);
    await tester.runAsync(
      () => cubit.watchBots(
        p1: BotPlayer(deck: buildStarterDeck(.red)),
        p2: BotPlayer(deck: buildStarterDeck(.blue)),
        p1Handle: 'Red',
        p2Handle: 'Blue',
        seed: 7,
      ),
    );
    cubit.pauseReplay();
    await show(tester, cubit);
    for (final viewer in ViewerRole.values) {
      cubit
        ..setReplayViewer(viewer)
        ..stepReplayTurn();
      await tester.pumpAndSettle();
      final active = table(cubit);
      final name = active.handleOf(active.projectedState.activePlayer);
      expect(find.text("$name's turn"), findsOneWidget);
    }
  });

  test('a copied log calls only the player without a name "you"', () {
    String copied(String p1Handle, {PlayerSeat? viewer = .p1}) =>
        formatActionLogText(
          entries: const [
            GameLogEntry(
              sequence: 1,
              turnNumber: 1,
              actor: .p1,
              type: 'turnStarted',
              message: "Turn 1 started. It is P1's turn.",
            ),
          ],
          p1Handle: p1Handle,
          p2Handle: 'Bo',
          words: const GameWords(),
          viewerSeat: viewer,
        );
    expect(copied('You'), endsWith('It is your turn.'));
    expect(copied('Ana'), endsWith("It is Ana's turn."));
    // A stranger with that name.
    expect(copied('You', viewer: .p2), endsWith("It is You's turn."));
  });

  test('a stranger with the name "You" is not the player', () async {
    final local = await replay();
    final record = table(local).replayRecord!;
    await local.loadReplay(
      record: record,
      p1Handle: 'You',
      p2Handle: 'Ana',
      viewer: .p2,
    );
    expect(table(local).ownSeat, PlayerSeat.p2);
    local.setReplayViewer(.p1);
    expect(table(local).ownSeat, PlayerSeat.p2);
    // And whoever only watches is nobody there.
    await local.loadReplay(record: record, p1Handle: 'You', p2Handle: 'Ana');
    expect(table(local).ownSeat, isNull);
  });

  testWidgets('a hand of the player is "your" hand', (tester) async {
    final semantics = tester.ensureSemantics();
    final cubit = await replay();
    cubit.setReplayViewer(.spectator, openHands: true);
    await show(tester, cubit);
    expect(find.bySemanticsLabel('Your hand'), findsOneWidget);
    expect(find.bySemanticsLabel('Hand of Solo Bot'), findsOneWidget);
    semantics.dispose();
  });
}
