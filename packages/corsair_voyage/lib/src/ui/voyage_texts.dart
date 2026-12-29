import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'voyage_parts.dart';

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

/// Whether an [OutcomePart] is good for the player.
enum OutcomeKind {
  /// The player pays or loses it.
  loss,

  /// More gold.
  gold,

  /// Anything else that helps.
  gain,

  /// Neither.
  nothing,
}

/// One thing that a choice costs or brings, as in `-50 gold`.
typedef OutcomePart = ({String text, IconData icon, OutcomeKind kind});

/// What a [choice] costs and brings if luck is on its side, the costs first.
List<OutcomePart> outcomeParts(EncounterChoice choice) {
  final EncounterChoice(:gold, :lives, :lostCards) = choice;
  final parts = <OutcomePart>[
    if (gold < 0) (text: '$gold gold', icon: RealmIcons.coins, kind: .loss),
    if (lives < 0)
      (
        text: 'Costs ${counted(-lives, 'life', 'lives')}',
        icon: RealmIcons.heartBreak,
        kind: .loss,
      ),
    if (lostCards > 0)
      (
        text:
            'You lose ${counted(lostCards, 'random card')} with all '
            'copies',
        icon: RealmIcons.minusCircle,
        kind: .loss,
      ),
    if (gold > 0) (text: '+$gold gold', icon: RealmIcons.coins, kind: .gold),
    if (lives > 0)
      (
        text: '+${counted(lives, 'life', 'lives')}',
        icon: RealmIcons.heart,
        kind: .gain,
      ),
    if (choice.treasures > 0)
      (
        text: counted(choice.treasures, 'treasure'),
        icon: RealmIcons.package,
        kind: .gain,
      ),
    if (choice.customCards > 0)
      (
        text: counted(choice.customCards, 'rare card'),
        icon: RealmIcons.sparkle,
        kind: .gain,
      ),
    if (choice.cards > 0)
      (
        text: counted(choice.cards, 'new card'),
        icon: RealmIcons.cards,
        kind: .gain,
      ),
    if (choice.upgrades > 0)
      (
        text: 'Upgrades ${counted(choice.upgrades, 'random card')}',
        icon: RealmIcons.arrowUp,
        kind: .gain,
      ),
  ];
  return parts.isEmpty
      ? const [
          (text: 'Nothing happens', icon: RealmIcons.sailboat, kind: .nothing),
        ]
      : parts;
}

/// What a [choice] is mostly about: the best that it can bring, or else what it
/// costs.
({IconData icon, VoyageTone tone}) mainOutcome(EncounterChoice choice) =>
    switch (choice) {
      EncounterChoice(treasures: > 0) => (
        icon: RealmIcons.package,
        tone: .treasure,
      ),
      EncounterChoice(customCards: > 0) => (
        icon: RealmIcons.sparkle,
        tone: .treasure,
      ),
      EncounterChoice(lives: > 0) => (icon: RealmIcons.heart, tone: .life),
      EncounterChoice(upgrades: > 0) => (
        icon: RealmIcons.arrowUp,
        tone: .upgrade,
      ),
      EncounterChoice(cards: > 0) => (icon: RealmIcons.cards, tone: .card),
      EncounterChoice(gold: > 0) => (icon: RealmIcons.coins, tone: .gold),
      _ => (icon: outcomeParts(choice).first.icon, tone: .calm),
    };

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
