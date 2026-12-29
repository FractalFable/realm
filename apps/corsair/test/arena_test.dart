import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final engine = ArenaEngine(buildDefaultCorsairCatalog());
  late MemoryAppStorage storage;

  setUp(() => storage = MemoryAppStorage());

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  /// Opens the app as if the page was loaded, with what the device kept.
  Future<void> open(WidgetTester tester, {String? at}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(storage: storage),
        initialLocation: at,
      ),
    );
    await tester.pumpAndSettle();
  }

  ArenaRun run() => ArenaStore(storage).load()!;

  /// Keeps a run with a whole deck.
  ArenaRun draft({int losses = 0}) {
    var run = ArenaRun(seed: 5);
    run = engine.chooseLeader(run, engine.leaderOffers(run).first.id);
    while (engine.stageOf(run) == .draft) {
      run = engine.pick(run, engine.offerIn(run)!.cards.first.id);
    }
    run = run.copyWith(losses: losses);
    ArenaStore(storage).save(run);
    return run;
  }

  TableCubit table(WidgetTester tester) =>
      tester.element(find.byType(GameTableScreen)).read<TableCubit>();

  testWidgets('from the lobby through the draft, which a reload keeps', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'corsair_mode_arena_button');
    await tap(tester, 'corsair_arena_leader_0');
    await tap(tester, 'corsair_arena_take_1');
    expect(run().deckSize, 2);
    await open(tester, at: CorsairRoutes.arena);
    expect(find.text('2 of 50 cards'), findsOneWidget);
    while (engine.stageOf(run()) == .draft) {
      await tap(tester, 'corsair_arena_take_0');
    }
    expect(byName('corsair_arena_play'), findsOneWidget);
  });

  testWidgets('a card of the deck gets large below the mouse and on a tap', (
    tester,
  ) async {
    var kept = engine.chooseLeader(
      ArenaRun(seed: 5),
      engine.leaderOffers(ArenaRun(seed: 5)).first.id,
    );
    kept = engine.pick(kept, engine.offerIn(kept)!.cards.first.id);
    ArenaStore(storage).save(kept);
    await open(tester, at: CorsairRoutes.arena);
    final card = byName('corsair_arena_row_${kept.deck.keys.single}');
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pump(CardPreviewHost.delay);
    await tester.pump();
    expect(byName('corsair_card_preview'), findsOneWidget);
    // On the web, an empty node for screen readers would take every click.
    final page = tester.getSize(find.byType(CardPreviewHost).last);
    final inTheWay = <SemanticsNode>[];
    bool visit(SemanticsNode node) {
      if (node.childrenCount == 0 &&
          node.rect.size == page &&
          node.hitTestBehavior != .transparent) {
        inTheWay.add(node);
      }
      node.visitChildren(visit);
      return true;
    }

    visit(
      tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    expect(inTheWay, isEmpty);
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(byName('corsair_card_preview'), findsNothing);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(byName('corsair_card_detail_close'), findsOneWidget);
  });

  testWidgets('a match is played with the drafted decks, and counts', (
    tester,
  ) async {
    final before = draft();
    final match = engine.match(before)!;
    await open(tester, at: CorsairRoutes.arena);
    await tap(tester, 'corsair_arena_play');
    final active = table(tester).state as TableActive;
    expect(active.projectedState.matchId, match.id);
    expect(active.projectedState.p1.leader.cardId, before.leaderId);
    expect(active.projectedState.p2.leader.cardId, match.opponentDeck.leaderId);
    expect(
      find.textContaining('(${match.opponentDeck.leaderId})'),
      findsWidgets,
    );

    // Leaving is not losing, and the same match goes on after a reload.
    await tap(tester, 'corsair_back');
    expect(find.text('Continue Match'), findsOneWidget);
    expect(run().losses, 0);
    await open(tester, at: CorsairRoutes.arenaMatch);
    await table(tester).concede();
    await tester.pumpAndSettle();
    expect((run().losses, run().trades), (1, 3));
    // It is no result of a deck of the player.
    expect(MatchLogStore(storage).results(), isEmpty);
    await tap(tester, 'corsair_back');
    expect(find.text('You lost. Improve your deck'), findsOneWidget);
  });

  testWidgets('the deck of a run that is over goes to the decks', (
    tester,
  ) async {
    draft(losses: 2);
    await open(tester, at: CorsairRoutes.arena);
    await tap(tester, 'corsair_arena_play');
    await table(tester).concede();
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_back');
    expect(find.text('Your run is over'), findsOneWidget);
    await tap(tester, 'corsair_arena_save_deck');
    final decks = tester
        .element(byName('corsair_shell_scaffold'))
        .read<DeckBuilderCubit>();
    expect(
      (decks.state as DeckBuilderReady).decks.map((deck) => deck.name),
      contains(startsWith('Arena: ')),
    );
  });

  testWidgets('without a match, its address leads to the arena', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.arenaMatch);
    expect(byName('corsair_arena_leader_0'), findsOneWidget);
  });
}
