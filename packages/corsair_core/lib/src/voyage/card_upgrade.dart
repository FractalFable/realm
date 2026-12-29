import 'package:meta/meta.dart';

import '../ability.dart';
import '../card_catalog.dart';
import 'voyage_json.dart';

/// A change that makes a card better for the rest of a voyage.
@immutable
class CardUpgrade {
  /// Creates a [CardUpgrade].
  const CardUpgrade({
    required this.id,
    required this.name,
    required this.text,
    this.power = 0,
    this.cost = 0,
    this.counter = 0,
    this.life = 0,
    this.keywords = const {},
    this.abilities = const [],
    this.replacedText,
    this.replacesAbilities = false,
  });

  /// Reads an upgrade from a pack file. [where] is for the message if it is
  /// wrong.
  factory CardUpgrade.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'id', 'name', 'text', 'power', 'cost', 'counter', 'life', 'keywords', //
      'abilities', 'replacedText', 'replacesAbilities',
    });
    return CardUpgrade(
      id: read.id('id'),
      name: read.text('name'),
      text: read.text('text'),
      power: read.number('power', min: -20000, max: 20000),
      cost: read.number('cost', min: -10, max: 10),
      counter: read.number('counter', min: -5000, max: 5000),
      life: read.number('life', min: -5, max: 5),
      keywords: {
        for (final name in read.texts('keywords'))
          read.guard('keywords', () => CardKeyword.fromName(name)),
      },
      abilities: [
        for (final ability in read.objects('abilities'))
          read.guard('abilities', () => CardAbility.fromJson(ability)),
      ],
      replacedText: read.optionalText('replacedText'),
      replacesAbilities: read.flag('replacesAbilities'),
    );
  }

  /// Differs from the other upgrades of the same card.
  final String id;

  /// A word or two, such as `Sharper`.
  final String name;

  /// What changes, as a rules text for players.
  final String text;

  /// Added to the power.
  final int power;

  /// Added to the cost, so better if negative. It never falls below 0.
  final int cost;

  /// Added to the Counter value.
  final int counter;

  /// Added to the Life of a Leader.
  final int life;

  /// Keywords that the card gets.
  final Set<CardKeyword> keywords;

  /// Abilities that the card gets.
  final List<CardAbility> abilities;

  /// The new rules text, or `null` to put [text] below the old one.
  final String? replacedText;

  /// Whether the card loses the abilities that it had.
  final bool replacesAbilities;

  /// This upgrade, where the text calls Energy [energy].
  CardUpgrade withWord(String energy) => CardUpgrade(
    id: id,
    name: name,
    text: text.replaceAll('Energy', energy),
    power: power,
    cost: cost,
    counter: counter,
    life: life,
    keywords: keywords,
    abilities: abilities,
    replacedText: replacedText?.replaceAll('Energy', energy),
    replacesAbilities: replacesAbilities,
  );
}

/// How often one card can be upgraded.
const int maxUpgradesPerCard = 3;

/// [card] with [upgrades], as a card of its own.
///
/// Its ID says which upgrades it has, so the same card with others can be in the
/// same match. Its picture stays. Give it the printed card and all upgrades at
/// once, not the result of another call.
CardDefinition upgradedCard(CardDefinition card, List<CardUpgrade> upgrades) {
  if (upgrades.isEmpty) {
    return card;
  }
  var power = card.power;
  var cost = card.cost;
  var counter = card.counter;
  var life = card.life;
  var text = card.effectText;
  var ownText = text;
  var notes = <UpgradeNote>[];
  final abilityNames = <String, String>{};
  final keywords = {...card.keywords};
  var abilities = [...card.abilities];
  for (final (index, upgrade) in upgrades.indexed) {
    if (power != null) {
      power += upgrade.power;
      if (card.type == .leader && power < 1) {
        power = 1;
      }
    }
    if (cost != null) {
      cost = cost + upgrade.cost < 0 ? 0 : cost + upgrade.cost;
    }
    if (life != null) {
      life = life + upgrade.life < 1 ? 1 : life + upgrade.life;
    }
    counter = counter + upgrade.counter < 0 ? 0 : counter + upgrade.counter;
    keywords.addAll(upgrade.keywords);
    if (upgrade.replacesAbilities) {
      // The Trigger is a text of its own, which stays.
      abilities = [
        for (final ability in abilities)
          if (ability.trigger == .lifeTrigger) ability,
      ];
    }
    for (final ability in upgrade.abilities) {
      // Two of the same upgrade, and both count as "once per turn".
      final id = '${ability.id}.$index';
      abilities.add(CardAbility.fromJson({...ability.toJson(), 'id': id}));
      abilityNames[id] = upgrade.name;
    }
    if (upgrade.replacedText case final replaced?) {
      text = replaced;
      ownText = '';
      notes = [(name: upgrade.name, text: replaced)];
    } else {
      text = [
        if (text.isNotEmpty) text,
        '${upgrade.name}: ${upgrade.text}',
      ].join('\n');
      notes.add((name: upgrade.name, text: upgrade.text));
    }
  }
  return CardDefinition(
    id: [card.id, for (final upgrade in upgrades) upgrade.id].join('+'),
    name: card.type == .leader ? card.name : '${card.name} +${upgrades.length}',
    type: card.type,
    colors: card.colors,
    cost: cost,
    power: power,
    life: life,
    counter: counter,
    attributes: card.attributes,
    traits: card.traits,
    keywords: keywords,
    effectText: text,
    triggerText: card.triggerText,
    abilities: abilities,
    imagePath: card.imagePath,
    setCode: card.setCode,
    rarity: card.rarity,
    isUnfinished: card.isUnfinished,
    changes: CardChanges(
      before: card,
      names: [
        for (final upgrade in upgrades)
          if (upgrade.abilities.isNotEmpty ||
              upgrade.replacesAbilities ||
              upgrade.replacedText != null)
            upgrade.name,
      ],
      ownText: ownText,
      notes: List.unmodifiable(notes),
      abilityNames: Map.unmodifiable(abilityNames),
      pictured: card.changes?.pictured,
      isBare: card.changes?.isBare ?? false,
    ),
  );
}

const _ownFighter = TargetFilter(owner: .self, zone: .leaderOrCharacter);
const _enemyCharacter = TargetFilter(owner: .opponent, zone: .character);

/// Upgrades that work for any card of their kind.
const List<CardUpgrade> standardUpgrades = [
  CardUpgrade(id: 'power', name: 'Sharper', text: '+1000 power.', power: 1000),
  CardUpgrade(id: 'cost', name: 'Lighter', text: 'Costs 1 less.', cost: -1),
  CardUpgrade(
    id: 'counter',
    name: 'Warier',
    text: 'Counter +1000.',
    counter: 1000,
  ),
  CardUpgrade(id: 'rush', name: 'Swift', text: '[Rush]', keywords: {.rush}),
  CardUpgrade(
    id: 'blocker',
    name: 'Guarding',
    text: '[Blocker]',
    keywords: {.blocker},
  ),
  CardUpgrade(
    id: 'double',
    name: 'Fierce',
    text: '[Double Attack]',
    keywords: {.doubleAttack},
  ),
  CardUpgrade(
    id: 'evasive',
    name: 'Slippery',
    text: 'It cannot be blocked.',
    keywords: {.evasive},
  ),
  CardUpgrade(
    id: 'steadfast',
    name: 'Stubborn',
    text: 'Effects cannot K.O. it.',
    keywords: {.steadfast},
  ),
  CardUpgrade(
    id: 'draw',
    name: 'Clever',
    text: 'When you play this card, draw 1 card.',
    abilities: [
      CardAbility(
        id: 'voyage_draw',
        trigger: .onPlay,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  CardUpgrade(
    id: 'energy',
    name: 'Charged',
    text: 'When you play this card, add 1 rested Energy.',
    abilities: [
      CardAbility(
        id: 'voyage_energy',
        trigger: .onPlay,
        effects: [AddEnergyEffect(count: 1, active: false)],
      ),
    ],
  ),
  CardUpgrade(
    id: 'rally',
    name: 'Rousing',
    text:
        'When you play this card, give up to 1 of your Leader or Characters '
        '+2000 power during this turn.',
    abilities: [
      CardAbility(
        id: 'voyage_rally',
        trigger: .onPlay,
        effects: [
          ModifyPowerEffect(
            target: _ownFighter,
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardUpgrade(
    id: 'weaken',
    name: 'Daunting',
    text:
        "When you play this card, give up to 1 of your opponent's Characters "
        '-2000 power during this turn.',
    abilities: [
      CardAbility(
        id: 'voyage_weaken',
        trigger: .onPlay,
        effects: [
          ModifyPowerEffect(
            target: _enemyCharacter,
            delta: -2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
];

/// Whether [upgrade], one of [standardUpgrades], changes something about [card]
/// as it is now.
bool isUpgradeFor(CardUpgrade upgrade, CardDefinition card) {
  if (card.type == .leader) {
    return false;
  }
  final fights = card.type == .character;
  if (upgrade.keywords.isNotEmpty) {
    // Double Attack on a card for 1 would decide most matches.
    return fights &&
        !upgrade.keywords.every(card.keywords.contains) &&
        (!upgrade.keywords.contains(CardKeyword.doubleAttack) ||
            card.cost! >= 3);
  }
  if (upgrade.power != 0) {
    return fights;
  }
  if (upgrade.counter != 0) {
    return fights && card.counter < 2000;
  }
  if (upgrade.cost != 0) {
    return card.cost! >= 1;
  }
  return true;
}
