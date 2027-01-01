import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/moment_events.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Character that an effect plays moves once: to the place that its player
/// has chosen.
void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'unplaced',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!
      .copyWith(phase: .main, turnNumber: 5, clearPrompt: true);
  final [card, other, ...rest] = start.p1.deck;
  final base = start.p1.copyWith(
    deck: rest.skip(8).toList(),
    hand: rest.take(4).toList(),
    life: rest.skip(4).take(4).toList(),
    characters: [other],
  );

  final from = <String, PlayerBoardState>{
    'the hand': base.copyWith(hand: [card, ...base.hand]),
    'the trash': base.copyWith(trash: [card]),
    'Life': base.copyWith(life: [card, ...base.life]),
    'the deck': base.copyWith(deck: [card, ...base.deck]),
  };
  for (final MapEntry(key: name, value: board) in from.entries) {
    for (final viewer in ViewerRole.values) {
      test('from $name, as ${viewer.name} sees it', () {
        final before = start.copyWith(p1: board);
        final played = base.copyWith(characters: [other, card]);
        final asked = before.copyWith(
          sequence: 1,
          p1: played,
          pendingPrompt: ChooseOptionPrompt(
            player: .p1,
            controller: .p1,
            sourceInstanceId: card.instanceId,
            targetId: card.instanceId,
            abilityId: 'spot',
            labels: const ['Place 3', 'Place 2'],
            spots: const [2, 1],
          ),
        );
        final placed = asked.copyWith(
          sequence: 2,
          clearPrompt: true,
          p1: played.moved(card.instanceId, 2),
        );
        final origins = <String, TablePlace>{};
        List<CardMoved> moves(
          GameState a,
          GameState b,
          Map<String, TablePlace>? origins,
        ) => tableEffectsBetween(
          projectGameState(a, viewer),
          projectGameState(b, viewer),
          origins: origins,
        ).whereType<CardMoved>().toList();
        expect(moves(before, asked, origins), isEmpty);
        // It comes from where it was, and not from the question.
        final landing = moves(asked, placed, origins).single;
        final seesHand = viewer == ViewerRole.p1;
        expect(landing.from, switch (name) {
          'the hand' =>
            seesHand ? TablePlace.card(card.instanceId) : TablePlace.hand(.p1),
          'the trash' => TablePlace.trash(.p1),
          'Life' => TablePlace.life(.p1),
          _ => TablePlace.deck(.p1),
        });
        expect(landing.to, TablePlace.card(card.instanceId));
        expect(
          landing.turnsUp,
          name != 'the trash' && !(name == 'the hand' && seesHand),
        );
        // Who opens the table during the question cannot know it.
        expect(
          moves(asked, placed, null).single.from,
          const TablePlace.middle(),
        );

        final moments = momentsBetween(
          projectGameState(asked, viewer),
          projectGameState(placed, viewer),
          effects: [landing],
          catalog: catalog,
          styleOf: (_) => .slam,
        );
        expect(moments.single.moment, CardMoment.play);
      });
    }
  }
}
