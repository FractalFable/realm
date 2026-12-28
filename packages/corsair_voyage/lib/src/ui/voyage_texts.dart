import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// `2 cards`, or `1 card`.
String counted(int count, String one, [String? many]) =>
    '$count ${count == 1 ? one : many ?? '${one}s'}';

/// The colors of [card], as in `Red / Blue`.
String colorsText(CardDefinition card) => [
  for (final color in CardColor.values)
    if (card.colors.contains(color)) colorText(color),
].join(' / ');

/// The name of [color], as in `Red`.
String colorText(CardColor color) =>
    '${color.name[0].toUpperCase()}${color.name.substring(1)}';

/// What a place on the map is called, with its icon.
({String label, IconData icon}) placeText(VoyagePlace place) => switch (place) {
  .fight => (label: 'Fight', icon: RealmIcons.sword),
  .elite => (label: 'Elite', icon: RealmIcons.shieldStar),
  .boss => (label: 'Boss', icon: RealmIcons.castleTurret),
  .encounter => (label: 'Encounter', icon: RealmIcons.question),
  .market => (label: 'Market', icon: RealmIcons.coins),
  .harbor => (label: 'Harbor', icon: RealmIcons.anchor),
  .treasure => (label: 'Treasure', icon: RealmIcons.package),
};

/// What a [choice] costs and brings, as in `-50 gold, upgrades 2 cards`, or
/// `60%: +50 gold. Otherwise: costs 1 life`.
String choiceText(EncounterChoice choice) {
  final text = _outcomeText(choice);
  return switch (choice.otherwise) {
    null => text,
    final otherwise =>
      '${choice.chance}% chance: ${_small(text)}. '
          'Otherwise: ${_small(_outcomeText(otherwise))}',
  };
}

String _small(String text) => '${text[0].toLowerCase()}${text.substring(1)}';

String _outcomeText(EncounterChoice choice) {
  final parts = [
    if (choice.gold != 0) '${choice.gold > 0 ? '+' : ''}${choice.gold} gold',
    if (choice.lives < 0) 'costs ${counted(-choice.lives, 'life', 'lives')}',
    if (choice.lives > 0) '+${counted(choice.lives, 'life', 'lives')}',
    if (choice.lostCards > 0)
      'you lose ${counted(choice.lostCards, 'random card')} with all copies',
    if (choice.treasures > 0) counted(choice.treasures, 'treasure'),
    if (choice.customCards > 0) counted(choice.customCards, 'rare card'),
    if (choice.cards > 0) counted(choice.cards, 'new card'),
    if (choice.upgrades > 0)
      'upgrades ${counted(choice.upgrades, 'random card')}',
  ];
  if (parts.isEmpty) {
    return 'Nothing happens';
  }
  final text = parts.join(', ');
  return '${text[0].toUpperCase()}${text.substring(1)}';
}

/// What makes the opponent of [fight] stronger than its deck.
List<String> strengthsOf(VoyageFight fight) => [
  switch (fight.difficulty) {
    .novice => 'Plays like a beginner',
    .standard => 'Plays well',
    .tactical => 'Thinks ahead',
    .planning => 'Plans whole turns',
  },
  if (fight.opponentUpgrades > 0)
    'Has upgraded ${counted(fight.opponentUpgrades, 'card')}',
  for (final treasure in fight.opponentTreasures)
    '${treasure.name}: ${treasure.text}',
];

/// What the upgrades of [card] say, a line each, or `null` if it has none. They
/// are not on its picture.
String? upgradesText(CardDefinition card) {
  final before = card.changes?.before?.effectText;
  if (before == null) {
    return null;
  }
  final text = card.effectText;
  return text.startsWith(before)
      ? text.substring(before.length).trimLeft()
      : text;
}
