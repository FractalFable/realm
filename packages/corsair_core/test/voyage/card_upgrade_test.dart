import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final lookout = catalog.require('EX01-002');
  CardUpgrade standard(String id) =>
      standardUpgrades.firstWhere((upgrade) => upgrade.id == id);

  test('an upgraded card is a card of its own with the same picture', () {
    final card = CardDefinition.fromJson({
      ...lookout.toJson(),
      'imagePath': 'a/b.webp',
    });
    final better = upgradedCard(card, [
      standard('power'),
      standard('rush'),
      standard('counter'),
    ]);
    expect(better.id, 'EX01-002+POWER+RUSH+COUNTER');
    expect(better.name, 'Crimson Lookout +3');
    expect(better.power, 3000);
    expect(better.counter, 2000);
    expect(better.keywords, {CardKeyword.rush});
    expect(better.imagePath, 'a/b.webp');
    expect(better.abilities.length, card.abilities.length);
    expect(
      better.effectText,
      '${card.effectText}\nSharper: +1000 power.\nSwift: [Rush]\n'
      'Warier: Counter +1000.',
    );
    expect(better.isUnscripted, isFalse);
  });

  test('no upgrade leaves the card alone, and the cost stops at 0', () {
    expect(upgradedCard(lookout, const []), same(lookout));
    final free = upgradedCard(lookout, [standard('cost'), standard('cost')]);
    expect(free.cost, 0);
    expect(isUpgradeFor(standard('cost'), free), isFalse);
  });

  test('a Leader keeps the name and gets Life', () {
    final leader = upgradedCard(catalog.require('EX01-001'), const [
      CardUpgrade(id: 'heart', name: 'Heart', text: '+2 Life.', life: 2),
    ]);
    expect(leader.life, 7);
    expect(leader.name, 'Captain Vael, Crimson Vanguard');
    expect(standardUpgrades.any((u) => isUpgradeFor(u, leader)), isFalse);
  });

  test('only upgrades that change something are for a card', () {
    List<String> idsFor(String cardId) => [
      for (final upgrade in standardUpgrades)
        if (isUpgradeFor(upgrade, catalog.require(cardId))) upgrade.id,
    ];
    // An Event cannot fight.
    expect(idsFor('EX01-007'), ['cost', 'draw', 'energy', 'rally', 'weaken']);
    // Has a Counter of 2000, and is too cheap for Double Attack.
    expect(idsFor('EX01-003'), isNot(contains('counter')));
    expect(idsFor('EX01-003'), isNot(contains('double')));
    expect(idsFor('EX01-005'), contains('double'));
    expect(idsFor('EX01-005'), isNot(contains('rush')));
  });

  test('no upgrade makes a card impossible', () {
    const worse = CardUpgrade(
      id: 'worse',
      name: 'Worse',
      text: 'Everything is less.',
      power: -20000,
      cost: -10,
      counter: -5000,
      life: -5,
    );
    final weak = upgradedCard(lookout, [worse, worse]);
    expect((weak.cost, weak.counter), (0, 0));
    final leader = upgradedCard(catalog.require('EX01-001'), [worse, worse]);
    expect((leader.life, leader.power), (1, 1));
  });

  test('the Trigger of a card stays when its other abilities go', () {
    final card = catalog.byId.values.firstWhere(
      (card) => card.abilities.any((a) => a.trigger == .lifeTrigger),
    );
    final changed = upgradedCard(card, [
      const CardUpgrade(
        id: 'new',
        name: 'New',
        text: 'Nothing.',
        replacesAbilities: true,
      ),
    ]);
    expect(changed.triggerText, card.triggerText);
    expect(changed.abilities.single.trigger, AbilityTrigger.lifeTrigger);
  });

  test('an upgrade can replace the text and the abilities', () {
    final other = upgradedCard(lookout, [
      const CardUpgrade(
        id: 'new',
        name: 'New',
        text: 'Does nothing now.',
        replacedText: 'Nothing.',
        replacesAbilities: true,
      ),
      standard('draw'),
    ]);
    expect(other.effectText, startsWith('Nothing.\n'));
    expect(other.abilities, hasLength(1));
    // The new text is that of the upgrade, and nothing is left of the old one.
    expect(other.ownText, isEmpty);
    expect(other.upgradeNotes, [
      (name: 'New', text: 'Nothing.'),
      (name: standard('draw').name, text: standard('draw').text),
    ]);
  });

  test('an ability knows the upgrade that it is from', () {
    final twice = upgradedCard(lookout, [
      standard('cost'),
      standard('draw'),
      standard('draw'),
    ]);
    expect(
      [for (final ability in twice.abilities) twice.upgradeOf(ability)],
      [
        for (final _ in lookout.abilities) null,
        standard('draw').name,
        standard('draw').name,
      ],
    );
    for (final ability in lookout.abilities) {
      expect(lookout.upgradeOf(ability), isNull);
    }
    // Whoever watches the match gets the card as text.
    final sent = CardDefinition.fromWholeJson(
      jsonDecode(jsonEncode(twice.toWholeJson())) as Map<String, Object?>,
    );
    expect(sent.changes!.abilityNames, twice.changes!.abilityNames);
    // An older app does not send them.
    final old = twice.toWholeJson();
    (old['changes']! as Map).remove('abilityNames');
    expect(CardDefinition.fromWholeJson(old).changes!.abilityNames, isEmpty);
  });

  test('what upgrades say is apart from the text of the card', () {
    expect(lookout.ownText, lookout.effectText);
    expect(lookout.upgradeNotes, isEmpty);
    final better = upgradedCard(lookout, [standard('cost'), standard('cost')]);
    expect(better.ownText, lookout.effectText);
    final note = (name: standard('cost').name, text: standard('cost').text);
    expect(better.upgradeNotes, [note, note]);
    // One that only voyages have has a text of its own.
    final custom = lookout.asCustom();
    expect(custom.ownText, lookout.effectText);
    expect(
      upgradedCard(custom, [standard('cost')]).ownText,
      lookout.effectText,
    );
  });

  test('the same ability twice works twice in a match', () {
    final card = upgradedCard(catalog.require('EX01-003'), [
      standard('draw'),
      standard('draw'),
      standard('energy'),
    ]);
    final cards = CardCatalog.merge([
      ...catalog.packs,
      CardPackManifest(packId: 'x', name: 'x', version: '1', cards: [card]),
    ]);
    final engine = GameEngine(cards);
    final deck = DeckList(
      name: 'x',
      leaderId: 'EX01-001',
      mainDeck: [DeckEntry(cardId: card.id, count: 30)],
    );
    var state = (engine.createMatch(
      matchId: 'm',
      p1Deck: deck,
      p2Deck: deck,
      seed: 3,
      terms: const MatchTerms(
        freeDecks: true,
        p1: SeatTerms(extraEnergy: 3),
        p2: SeatTerms(extraEnergy: 3),
      ),
    ) as EngineOk<GameState>).value;
    void act(GameAction action) {
      final seat = state.pendingPrompt?.player ?? state.activePlayer;
      state = (engine.applyAction(
        state,
        seat,
        action,
      ) as EngineOk<GameState>).value;
    }

    act(const ChooseTurnOrderAction(goFirst: true));
    act(const MulliganAction(keepHand: true));
    act(const MulliganAction(keepHand: true));
    final before = state.boardOf(state.activePlayer);
    act(PlayCardAction(handInstanceId: before.hand.first.instanceId));
    final after = state.boardOf(state.activePlayer);
    expect(after.hand.length, before.hand.length - 1 + 2);
    expect(after.restedEnergy, 2 + 1);
  });

  test('it knows what its picture does not show', () {
    expect(lookout.changes, isNull);
    final better = upgradedCard(lookout, [standard('cost'), standard('draw')]);
    expect(better.changes!.before, same(lookout));
    expect(better.changes!.names, ['Clever']);
    expect(better.changes!.pictured, isNull);
    expect(better.toJson().keys, everyElement(isIn(CardDefinition.jsonKeys)));

    // The picture of another card stays wrong, also after an upgrade.
    final other = catalog.require('EX01-003');
    final borrowed = lookout.asCustom(pictured: other);
    expect(borrowed.toJson(), lookout.toJson());
    final both = upgradedCard(borrowed, [standard('power')]);
    expect(both.changes!.pictured, same(other));
    expect(both.changes!.before, same(borrowed));
    expect(both.changes!.isBare, isFalse);

    // Art of its own says nothing, also after an upgrade.
    final bare = upgradedCard(lookout.asCustom(isBare: true), [
      standard('power'),
    ]);
    expect((bare.changes!.isBare, bare.changes!.pictured), (true, null));
  });
}
