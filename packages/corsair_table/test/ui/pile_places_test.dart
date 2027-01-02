import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/pile_places.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../with_energy_button.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  setUpAll(loadRealmFonts);

  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);
  final start = engine
      .createMatch(
        matchId: 'places',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final pool = start.p1.deck;
  final trash = pool.take(3).toList();
  final ids = [for (final card in trash) card.instanceId];

  /// p1 chooses up to three cards of the trash, or of the hand if they are
  /// [inHand], that go [to] a pile with [others] in it.
  GameState choosing(
    CardDestination to, {
    int others = 4,
    bool inHand = false,
  }) => start
      .withBoard(
        .p1,
        start.p1.copyWith(
          trash: inHand ? const [] : trash,
          hand: inHand ? trash : const [],
          life: to.isLife ? pool.skip(3).take(others).toList() : const [],
          deck: to.isLife
              ? pool.skip(20).toList()
              : pool.skip(3).take(others).toList(),
        ),
      )
      .copyWith(
        phase: .main,
        turnNumber: 3,
        activePlayer: .p1,
        pendingPrompt: SelectTargetsPrompt(
          player: .p1,
          sourceInstanceId: start.p1.leader.instanceId,
          abilityId: 'a',
          candidateInstanceIds: ids,
          minTargets: 0,
          maxTargets: 3,
          pendingEffect: MoveCardsEffect(
            target: TargetFilter(owner: .self, zone: inHand ? .hand : .trash),
            to: to,
            maxTargets: 3,
          ),
        ),
      );

  test('the places have names from the nearer end that was asked for', () {
    expect(
      [for (var i = 0; i < 4; i++) pilePlace(i, size: 4)],
      ['Top', '2nd', '3rd', 'Bottom'],
    );
    expect(
      [for (var i = 1; i < 4; i++) pilePlace(i, size: 4, fromBottom: true)],
      ['3rd from bottom', '2nd from bottom', 'Bottom'],
    );
    expect(pilePlace(10, size: 40), '11th');
    expect(pilePlace(20, size: 40), '21st');
    expect(pilePlace(0, size: 1), 'Top');
  });

  for (final to in const [
    CardDestination.lifeTop,
    CardDestination.lifeBottom,
    CardDestination.deckTop,
    CardDestination.deckBottom,
  ]) {
    for (final others in [0, 1, 4]) {
      // An empty deck ends the match.
      if (!to.isLife && others == 0) continue;
      test('what a card says for $to is where the match puts it, with $others '
          'in the pile', () {
        final state = choosing(to, others: others);
        for (final chosen in [
          [ids[2]],
          [ids[1], ids[0]],
          [ids[2], ids[0], ids[1]],
        ]) {
          final after = engine
              .applyAction(
                state,
                .p1,
                SelectTargetsAction(targetInstanceIds: chosen),
              )
              .valueOrNull!;
          final pile = to.isLife ? after.p1.life : after.p1.deck;
          expect(pile, hasLength(others + chosen.length));
          for (final id in chosen) {
            expect(
              chosenPlace(
                projectGameState(state, .p1),
                state.pendingPrompt,
                chosen,
                id,
              ),
              pilePlace(
                pile.indexWhere((card) => card.instanceId == id),
                size: pile.length,
                fromBottom: to == .lifeBottom || to == .deckBottom,
              ),
            );
          }
        }
      });
    }
  }

  test('only an order that counts has places', () {
    for (final to in const [
      CardDestination.hand,
      CardDestination.trash,
      CardDestination.deckShuffled,
    ]) {
      final state = choosing(to);
      final prompt = state.pendingPrompt! as SelectTargetsPrompt;
      expect(isOrderedBy(prompt), isFalse);
      expect(orderNote(prompt), isNull);
      expect(
        chosenPlace(projectGameState(state, .p1), prompt, ids, ids.first),
        isNull,
      );
    }
  });

  test('cards for one end of a deck get their order afterwards', () {
    final asked = choosing(.deckTopOrBottom);
    expect(
      orderNote(asked.pendingPrompt! as SelectTargetsPrompt),
      'Next, you choose the top or the bottom, and the order',
    );
    final next = engine
        .applyAction(
          asked,
          .p1,
          SelectTargetsAction(targetInstanceIds: ids.take(2).toList()),
        )
        .valueOrNull!;
    expect(next.pendingPrompt, isA<ArrangeCardsPrompt>());
  });

  test('of two cards for the same end, the second is further out', () {
    for (final (to, first) in [
      (CardDestination.lifeTopOrBottom, 0),
      (CardDestination.lifeTopOrBottom, 1),
    ]) {
      final asked = choosing(to);
      expect(
        orderNote(asked.pendingPrompt! as SelectTargetsPrompt),
        'You place number 1 first, and number 2 above or below it',
      );
      var state = asked;
      for (final action in [
        SelectTargetsAction(targetInstanceIds: ids.take(2).toList()),
        ChooseOptionAction(first),
        ChooseOptionAction(first),
      ]) {
        state = engine.applyAction(state, .p1, action).valueOrNull!;
      }
      final pile = to.isLife ? state.p1.life : state.p1.deck;
      final ends = first == 0 ? pile : pile.reversed;
      expect(
        [for (final card in ends.take(2)) card.instanceId],
        [ids[1], ids[0]],
      );
    }
  });

  for (final inHand in [false, true]) {
    testWidgets('cards ${inHand ? 'of the hand' : 'of the trash'} say where '
        'they go before the player confirms', (tester) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'places');
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            choosing(.lifeTop, others: 0, inHand: inHand),
            .p1,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final looks = PlayerLooks(MemoryAppStorage());
      addTearDown(looks.dispose);
      looks.look = looks.look.withTap(.several, isOneTap: true);
      await tester.pumpWidget(
        withEnergyButton(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF00695C,
            ),
            home: LookScope(
              looks: looks,
              child: BlocProvider.value(
                value: cubit,
                child: const GameTableScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('The first one goes on top'), findsOneWidget);

      final card = inHand ? 'corsair_hand_' : 'corsair_pick_';
      Future<void> tap(String key) async {
        await tester.tap(_key(key));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      void expectPlace(String id, String place) => expect(
        find.descendant(of: _key('$card$id'), matching: find.text(place)),
        findsOneWidget,
      );
      await tap('$card${ids[2]}');
      await tap('$card${ids[0]}');
      expectPlace(ids[2], 'Top');
      expectPlace(ids[0], 'Bottom');
      await tap('$card${ids[1]}');
      expectPlace(ids[0], '2nd');
      expectPlace(ids[1], 'Bottom');
      // Even for a player who wants no button, the order is not final yet.
      expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
      await tap(inHand ? 'corsair_confirm_targets' : 'corsair_pick_confirm');
      expect(
        (repo.sentMessages.whereType<SubmitMatchActionMessage>().single.action
                as SelectTargetsAction)
            .targetInstanceIds,
        [ids[2], ids[0], ids[1]],
      );
    });
  }
}
