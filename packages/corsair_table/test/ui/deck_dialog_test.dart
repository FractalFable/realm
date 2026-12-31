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

Finder _key(String name) => find.byKey(ValueKey(name));

final _dialog = _key('corsair_deck_dialog');

void main() {
  final catalog = buildStarterCatalog();
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);
  late FakeMatchSessionRepository server;
  late TableCubit cubit;

  setUp(() {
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
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pumpAndSettle();
  }

  Future<void> solo() => cubit.startSoloBot(playerDeck: red, botDeck: blue);

  testWidgets('a tap on the own deck shows all of its cards', (tester) async {
    await solo();
    await pumpTable(tester);
    await tester.tap(_key('corsair_deck_p1'));
    await tester.pumpAndSettle();

    expect(find.text('Your deck (50 cards)'), findsOneWidget);
    expect(_key('corsair_deck_card_${red.leaderId}'), findsOneWidget);
    for (final entry in red.mainDeck) {
      expect(_key('corsair_deck_card_${entry.cardId}'), findsOneWidget);
      expect(find.text(entry.cardId), findsOneWidget);
    }
    final board = table().bottomBoard;
    final hidden = board.deckCount + board.life.where((c) => !c.faceUp).length;
    expect(
      find.textContaining('$hidden of 50 are still in the deck'),
      findsOneWidget,
    );

    await tester.tap(_key('corsair_deck_close'));
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
  });

  testWidgets('the deck of the opponent stays closed', (tester) async {
    await solo();
    await pumpTable(tester);
    await tester.tap(_key('corsair_deck_p2'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
  });

  testWidgets('the menu opens it, too', (tester) async {
    await solo();
    await pumpTable(tester, size: const Size(390, 844));
    await tester.tap(_key('corsair_table_menu'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_view_deck'));
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);
  });

  testWidgets('the cards can be sorted', (tester) async {
    await solo();
    await pumpTable(tester);
    await open(tester);
    List<int> costs() {
      final cards =
          [
            for (final entry in red.mainDeck)
              (
                tester.getTopLeft(_key('corsair_deck_card_${entry.cardId}')),
                catalog.require(entry.cardId),
              ),
          ]..sort((a, b) {
            final byRow = a.$1.dy.compareTo(b.$1.dy);
            return byRow != 0 ? byRow : a.$1.dx.compareTo(b.$1.dx);
          });
      return [for (final (_, card) in cards) card.cost!];
    }

    final sorted = [...costs()]..sort();
    expect(costs(), sorted);
    await tester.tap(_key('corsair_deck_sort_type'));
    await tester.pumpAndSettle();
    expect(costs(), isNot(sorted));
  });

  group('online', () {
    GameState match() => GameEngine(catalog)
        .createMatch(matchId: 'online-1', p1Deck: red, p2Deck: blue, seed: 5)
        .valueOrNull!;

    MatchSnapshotMessage snapshot(
      GameState state, {
      ViewerRole viewer = .p2,
      DeckList? ownDeck,
    }) =>
        // As it comes from the server.
        MatchServerMessage.fromJson(
          MatchSnapshotMessage(
            state: projectGameState(state, viewer),
            p1Handle: 'Ann',
            p2Handle: 'Ben',
            ownDeck: ownDeck,
          ).toJson(),
        ) as MatchSnapshotMessage;

    testWidgets('it is the own deck, and goes on with the match', (
      tester,
    ) async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      final start = match();
      server.emit(snapshot(start, ownDeck: blue));
      await tester.pump();
      await pumpTable(tester);
      await open(tester);
      expect(_key('corsair_deck_card_${blue.leaderId}'), findsOneWidget);
      expect(find.textContaining('50 of 50'), findsOneWidget);

      // Later snapshots leave the deck out.
      final dealt = GameEngine(catalog)
          .applyAction(
            start,
            start.waitsFor!,
            const ChooseTurnOrderAction(goFirst: true),
          )
          .valueOrNull!;
      server.emit(snapshot(dealt));
      await tester.pumpAndSettle();
      expect(find.textContaining('45 of 50'), findsOneWidget);
    });

    testWidgets('nobody sees one who only watches, or whose server does not '
        'tell it', (tester) async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      for (final viewer in [ViewerRole.spectator, ViewerRole.p1]) {
        server.emit(snapshot(match(), viewer: viewer));
        await tester.pump();
        await pumpTable(tester);
        await open(tester);
        expect(_dialog, findsNothing);
      }
    });

    test('the deck of the last match is forgotten', () async {
      await cubit.joinOnlineMatch(matchId: 'online-1');
      server.emit(snapshot(match(), ownDeck: blue));
      await pumpEventQueue();
      expect(cubit.deckSeenOn(table())!.leaderId, blue.leaderId);
      await cubit.joinOnlineMatch(matchId: 'online-1');
      server.emit(snapshot(match()));
      await pumpEventQueue();
      expect(cubit.deckSeenOn(table()), isNull);
    });
  });

  testWidgets('with both sides, it is the deck of the side at the bottom', (
    tester,
  ) async {
    await cubit.startBothSides(
      firstDeck: red,
      secondDeck: blue,
      firstHandle: 'Red',
      secondHandle: 'Blue',
    );
    await pumpTable(tester);
    await open(tester);
    final own = table().bottomSeat == .p1 ? red : blue;
    expect(_key('corsair_deck_card_${own.leaderId}'), findsOneWidget);
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a phone on its side with large text', const Size(844, 390), 2.0),
    ('a full HD screen', const Size(1920, 1080), 1.0),
  ]) {
    for (final (brightness, seed) in [
      (Brightness.light, 0xFF6B2D5C),
      (Brightness.dark, 0xFF00695C),
    ]) {
      testWidgets('fits on $name, ${brightness.name}', (tester) async {
        await solo();
        await pumpTable(
          tester,
          size: size,
          brightness: brightness,
          seed: seed,
          textScale: scale,
        );
        await open(tester);
        expect(_dialog, findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      });
    }
  }
}
