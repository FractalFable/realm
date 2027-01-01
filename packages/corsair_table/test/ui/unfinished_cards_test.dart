import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// The starter cards, of which the red ones leave something out.
CardCatalog _catalog() {
  final json = buildStarterCatalog().manifest.toJson();
  return CardCatalog.fromManifest(
    CardPackManifest.fromJson({
      ...json,
      'cards': [
        for (final card in json['cards']! as List<Object?>)
          if (card case final Map<String, Object?> card)
            {
              ...card,
              if ((card['colors']! as List).contains('red')) 'unfinished': true,
            },
      ],
    }),
  );
}

final _toast = find.byKey(const ValueKey('realm_toast'));

void main() {
  final catalog = _catalog();
  TableActive tableOf(TableCubit cubit) => cubit.state as TableActive;

  Future<TableCubit> start(WidgetTester tester) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red), seed: 7);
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return cubit;
  }

  testWidgets('tells who plays with a card that leaves something out', (
    tester,
  ) async {
    final cubit = await start(tester);
    final leader = catalog.require(
      tableOf(cubit).projectedState.p1.leader.cardId,
    );
    String told(CardDefinition card) =>
        '${card.nameWithId}: part of its effect does not work yet.';
    // The Leader at once.
    expect(find.text(told(leader)), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(_toast, findsNothing);

    // The first player can play two Characters in one turn before long.
    List<CardInstance> playable() {
      final ProjectedPlayerBoard(
        visibleHand: hand,
        activeEnergy: energy,
      ) = tableOf(cubit)
          .projectedState
          .p1;
      final found = <CardInstance>[];
      var left = energy;
      for (final card in hand!) {
        final CardDefinition(:type, :cost, :id) = catalog.require(card.cardId);
        if (type == .character &&
            cost! <= left &&
            found.every((other) => other.cardId != id)) {
          found.add(card);
          left -= cost;
        }
      }
      return found;
    }

    Future<void> goOnUntil(int count, {int after = 0}) async {
      for (
        var i = 0;
        i < 30 &&
            !(tableOf(cubit).isViewerMainPhase &&
                tableOf(cubit).projectedState.turnNumber > after &&
                playable().length >= count);
        i++
      ) {
        await switch (tableOf(cubit).projectedState.pendingPrompt) {
          VisiblePrompt(prompt: ChooseTurnOrderPrompt()) => cubit.submitAction(
            const ChooseTurnOrderAction(goFirst: true),
          ),
          VisiblePrompt(prompt: MulliganPrompt()) => cubit.submitAction(
            const MulliganAction(keepHand: true),
          ),
          VisiblePrompt(prompt: SelectTargetsPrompt()) => cubit.submitAction(
            SelectTargetsAction(targetInstanceIds: const []),
          ),
          VisiblePrompt() => cubit.submitAction(
            const SelectRevealedCardAction(),
          ),
          _ => cubit.endTurn(),
        };
        await tester.pump();
        // Nobody can play before the start of a turn was seen.
        await tester.pump(const Duration(seconds: 5));
        expect(_toast, findsNothing);
      }
    }

    await goOnUntil(2);
    final [first, second, ...] = playable();
    Future<void> play(CardInstance card) async {
      await cubit.submitAction(PlayCardAction(handInstanceId: card.instanceId));
      await tester.pump();
      await tester.pump();
    }

    await play(first);
    final one = told(catalog.require(first.cardId));
    expect(find.text(one), findsOneWidget);
    // The second message comes at once, and keeps what the first one said.
    await play(second);
    expect(
      find.text('$one\n${told(catalog.require(second.cardId))}'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    // In a later turn, the old ones are over.
    final turn = tableOf(cubit).projectedState.turnNumber;
    await goOnUntil(1, after: turn);
    expect(tableOf(cubit).projectedState.turnNumber, greaterThan(turn));
    final [third, ...] = playable();
    await play(third);
    expect(find.text(told(catalog.require(third.cardId))), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  test('knows every way to play a card, and says nothing of hidden ones', () {
    CardDefinition ofType(CardType type) => catalog.manifest.cards.firstWhere(
      (card) => card.isUnfinished && card.type == type,
    );
    final event = ofType(.event);
    final character = ofType(.character);
    final whole = catalog.manifest.cards.firstWhere(
      (card) => !card.isUnfinished,
    );
    final state = GameEngine(catalog)
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.blue),
          p2Deck: buildStarterDeck(.red),
          seed: 7,
        )
        .valueOrNull!;
    ProjectedGameState seen(GameState state) => projectGameState(state, .p1);
    Set<String> told(String type, String message) => unfinishedPlayed(
      seen(state),
      seen(
        state.copyWith(
          sequence: state.sequence + 1,
          log: [
            ...state.log,
            GameLogEntry(
              sequence: state.sequence + 1,
              turnNumber: 1,
              actor: .p2,
              type: type,
              message: message,
            ),
          ],
        ),
      ),
      catalog,
    );

    // None of these cards is anywhere that the first player can see.
    for (final (type, card) in [
      ('cardPlayed', event),
      ('cardPlayed', character),
      ('counterEventPlayed', event),
      ('lifeTriggerActivated', character),
    ]) {
      expect(told(type, 'P2 played ${card.nameWithId}.'), {card.nameWithId});
    }
    expect(told('cardPlayed', 'P2 played ${whole.nameWithId}.'), isEmpty);
    expect(told('cardsTrashed', 'P2 lost ${event.nameWithId}.'), isEmpty);
    expect(unfinishedPlayed(seen(state), seen(state), catalog), isEmpty);
    // Only the Leader of the opponent.
    expect(unfinishedPlayed(null, seen(state), catalog), {
      catalog.require(state.p2.leader.cardId).nameWithId,
    });
  });

  test('names an upgraded card of a voyage once', () {
    final card = catalog.manifest.cards.firstWhere(
      (card) => card.isUnfinished && card.type == .leader,
    );
    final upgraded = [
      for (final id in ['A', 'B'])
        upgradedCard(card, [
          CardUpgrade(id: id, name: id, text: '', power: 1000),
        ]),
    ];
    final voyage = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        ...catalog.manifest.toJson(),
        'cards': [
          for (final card in [...catalog.manifest.cards, ...upgraded])
            card.toJson(),
        ],
      }),
    );
    final state = GameEngine(catalog)
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.blue),
          p2Deck: buildStarterDeck(.blue),
          seed: 7,
        )
        .valueOrNull!;
    final after = state.copyWith(
      sequence: state.sequence + 1,
      log: [
        GameLogEntry(
          sequence: state.sequence + 1,
          turnNumber: 1,
          actor: .p2,
          type: 'cardPlayed',
          message: 'P2 played ${upgraded.first.nameWithId}.',
        ),
      ],
    );
    expect(
      unfinishedPlayed(
        projectGameState(state, .p1),
        projectGameState(after, .p1),
        voyage,
      ),
      {card.nameWithId},
    );
  });

  test('the log names a card in every way to play it', () {
    // The table finds the card in these texts.
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog);
    final found = <String>{};
    for (var seed = 1; seed <= 4; seed++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: buildStarterDeck(.yellow),
            p2Deck: buildStarterDeck(.red),
            seed: seed,
          )
          .valueOrNull!;
      while (!state.isGameOver) {
        final seat = PlayerSeat.values.firstWhere(
          (seat) => engine.legalActions(state, seat).isNotEmpty,
        );
        state = engine
            .applyAction(state, seat, bot.chooseAction(state, seat))
            .valueOrNull!;
      }
      for (final entry in state.log) {
        if (const {
          'cardPlayed', 'counterEventPlayed', 'lifeTriggerActivated', //
        }.contains(entry.type)) {
          found.add(entry.type);
          expect(
            catalog.manifest.cards.where(
              (card) => entry.message.contains(card.nameWithId),
            ),
            hasLength(1),
            reason: entry.message,
          );
        }
      }
    }
    expect(found, {'cardPlayed', 'counterEventPlayed', 'lifeTriggerActivated'});
  });

  test('a card says in its JSON whether it leaves something out', () {
    final card = catalog.manifest.cards.firstWhere((card) => card.isUnfinished);
    expect(CardDefinition.fromJson(card.toJson()).isUnfinished, isTrue);
    expect(card.asCustom().isUnfinished, isTrue);
    final whole = catalog.manifest.cards.firstWhere(
      (card) => !card.isUnfinished,
    );
    expect(whole.toJson(), isNot(contains('unfinished')));
  });
}
