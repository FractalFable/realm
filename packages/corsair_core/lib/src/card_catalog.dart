import 'dart:convert';

import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_prices.dart';
import 'deck.dart';
import 'ex02_pack.dart';
import 'game_rules.dart';
import 'game_state.dart' show CardInstance;
import 'game_words.dart';
import 'json_fields.dart';
import 'learning/learning_path.dart';
import 'planning_bot.dart';
import 'simulation/real_results.dart';
import 'voyage/voyage_content.dart';

/// Official six colors of the card game.
enum CardColor {
  red,
  green,
  blue,
  purple,
  black,
  yellow;

  /// Parses a [CardColor] case-insensitively from [name].
  static CardColor fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'color', 'Unknown CardColor.');
  }
}

/// Structural card categories.
enum CardType {
  leader,
  character,
  event,
  stage;

  /// Parses a [CardType] case-insensitively from [name].
  static CardType fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'type', 'Unknown CardType.');
  }
}

/// How hard a card is to find in packs, from the most common on. The rules of a
/// match never look at it.
enum CardRarity {
  common,
  uncommon,
  rare,
  superRare,
  secretRare;

  /// Parses a [CardRarity] case-insensitively from [name].
  static CardRarity fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name.toLowerCase() == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'rarity', 'Unknown CardRarity.');
  }
}

/// Core keyword abilities recognized natively by the combat engine.
enum CardKeyword {
  rush,
  blocker,
  doubleAttack,
  banish,
  evasive,
  steadfast,

  /// Attacks in the turn it is played, but then only Characters.
  rushCharacters,

  /// Attacks active Characters, too.
  attacksActive,

  /// Among its player's cards, only those with this can be attacked.
  drawsAttacks,

  /// Not K.O.'d in battle.
  battleProof,

  /// Does not leave play through effects of the opponent.
  effectProof,

  /// Not K.O.'d by effects of the opponent, but they can remove it otherwise.
  koProof,

  /// Not rested by effects of the opponent.
  restProof,
  cannotAttack,
  cannotBlock,

  /// Cannot become rested, and so cannot attack or block either.
  cannotBeRested,

  /// Does not become active in the next refresh of its player.
  staysRested,

  /// Has none of its printed keywords and abilities.
  silenced,

  /// Has an attribute that is not printed on it. The effect says which one.
  moreAttributes,

  /// On a Leader: its player pays `count` less for the next card that fits
  /// `against`, if they pay for it.
  cheaperNextPlay,

  /// On a Leader: the Characters of its player come into play rested.
  playsRested,

  /// On a Leader: the [AbilityTrigger.onPlay] abilities of its player's
  /// Characters and Stages are off.
  noOnPlay,

  /// On a Leader: gets one of the Energy cards that its player gains in the
  /// Energy phase.
  takesNewEnergy,

  /// On a card in hand: no effect can play it.
  notPlayedByEffects,

  /// Attacks only if its player trashes `count` cards from their hand.
  paysToAttack,

  /// On a Leader: `count` of its player's rested Energy stay so in the next
  /// refresh. Used up by that, whatever its duration.
  energyStaysRested,

  /// On a Leader: its player has one more ability, which the effect names.
  givenAbility;

  /// Whether it is about the player of the Leader that has it.
  bool get isOfLeader => switch (this) {
    .cheaperNextPlay ||
    .playsRested ||
    .noOnPlay ||
    .takesNewEnergy ||
    .energyStaysRested ||
    .givenAbility => true,
    _ => false,
  };

  /// Whether an effect that gives it has to say how much.
  bool get isCounted => switch (this) {
    .cheaperNextPlay || .paysToAttack || .energyStaysRested => true,
    _ => false,
  };

  /// Whether this keyword is bad for the card that has it.
  bool get hinders => switch (this) {
    .cannotAttack ||
    .cannotBlock ||
    .cannotBeRested ||
    .staysRested ||
    .playsRested ||
    .noOnPlay ||
    .paysToAttack ||
    .energyStaysRested ||
    .silenced => true,
    _ => false,
  };

  /// Parses a [CardKeyword] from [name].
  static CardKeyword fromName(String name) {
    final normalized = name.trim();
    for (final value in values) {
      if (value.name.toLowerCase() == normalized.toLowerCase()) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'keyword', 'Unknown CardKeyword.');
  }
}

/// Combat damage attributes printed on Leaders and Characters.
enum CardAttribute {
  strike,
  slash,
  ranged,
  special,
  wisdom;

  /// Parses a [CardAttribute] case-insensitively from [name].
  static CardAttribute fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'attribute', 'Unknown CardAttribute.');
  }
}

/// Normalizes an alt-art or reprint card ID (e.g. `SET01-001_p1`) to its base
/// card number (`SET01-001`) for 4-copy deck legality checks.
String normalizeBaseCardId(String cardId) {
  final trimmed = cardId.trim().toUpperCase();
  final underscore = trimmed.indexOf('_');
  return underscore == -1 ? trimmed : trimmed.substring(0, underscore);
}

/// What one upgrade of a card says.
typedef UpgradeNote = ({String name, String text});

/// What is special about an upgraded card, or one that only voyages have. Its
/// picture stays the same.
@immutable
class const CardChanges({
  /// The card before its upgrades, or `null` if it has none.
  final CardDefinition? before,

  /// The names of the upgrades that no number and no keyword shows.
  final List<String> names = const [],

  /// What the card does without [notes], or `null` if that is all of its text.
  final String? ownText,

  /// What each upgrade says, with its name.
  final List<UpgradeNote> notes = const [],

  /// The name of the upgrade that each ability is from, by the ID of the
  /// ability. The card's own ones are not here.
  final Map<String, String> abilityNames = const {},

  /// The card on the picture if that is another one, so that nothing printed
  /// there is true.
  final CardDefinition? pictured,

  /// Whether the picture is only a picture, without the name, the numbers, and
  /// the text of any card.
  final bool isBare = false,
}) {
  factory CardChanges._fromJson(Map<String, Object?> json) => CardChanges(
    before: switch (json['before']) {
      final Map<Object?, Object?> card => CardDefinition.fromWholeJson(
        _castMap(card),
      ),
      _ => null,
    },
    names: [
      for (final name in json['names'] as List<Object?>? ?? const [])
        name! as String,
    ],
    ownText: json['ownText'] as String?,
    notes: [
      for (final raw in json['notes'] as List<Object?>? ?? const [])
        (
          name: (raw! as Map)['name'] as String,
          text: (raw as Map)['text'] as String,
        ),
    ],
    abilityNames: {
      for (final MapEntry(:key, :value)
          in (json['abilityNames'] as Map<Object?, Object?>? ?? const {})
              .entries)
        key! as String: value! as String,
    },
    pictured: switch (json['pictured']) {
      final Map<Object?, Object?> card => CardDefinition.fromJson(
        _castMap(card),
      ),
      _ => null,
    },
    isBare: json['isBare'] as bool? ?? false,
  );

  Map<String, Object?> _toJson() => {
    'before': ?before?.toWholeJson(),
    if (names.isNotEmpty) 'names': names,
    'ownText': ?ownText,
    if (notes.isNotEmpty)
      'notes': [
        for (final (:name, :text) in notes) {'name': name, 'text': text},
      ],
    if (abilityNames.isNotEmpty) 'abilityNames': abilityNames,
    'pictured': ?pictured?.toJson(),
    if (isBare) 'isBare': true,
  };
}

/// Immutable metadata and scripted abilities for one card printing.
@immutable
class CardDefinition {
  /// Creates and validates a [CardDefinition].
  factory CardDefinition({
    required String id,
    required String name,
    required CardType type,
    required Set<CardColor> colors,
    int? cost,
    int? power,
    int? life,
    int counter = 0,
    Set<CardAttribute> attributes = const {},
    List<String> traits = const [],
    Set<CardKeyword> keywords = const {},
    String effectText = '',
    String triggerText = '',
    List<CardAbility> abilities = const [],
    String? imagePath,
    String setCode = '',
    CardRarity? rarity,
    bool isUnfinished = false,
    CardChanges? changes,
  }) {
    final cleanId = id.trim().toUpperCase();
    final cleanName = name.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError.value(id, 'id', 'Card id must not be empty.');
    }
    if (cleanName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Card name must not be empty.');
    }
    if (colors.isEmpty) {
      throw ArgumentError.value(colors, 'colors', 'Card must have a color.');
    }
    if (type == .leader) {
      if (life == null || life <= 0) {
        throw ArgumentError.value(life, 'life', 'Leader must have life > 0.');
      }
      if (power == null || power <= 0) {
        throw ArgumentError.value(
          power,
          'power',
          'Leader must have power > 0.',
        );
      }
    } else if (cost == null || cost < 0) {
      throw ArgumentError.value(
        cost,
        'cost',
        'Non-leader card must have cost >= 0.',
      );
    }
    if (counter < 0) {
      throw ArgumentError.value(counter, 'counter', 'Counter must be >= 0.');
    }
    for (final keyword in keywords) {
      if (keyword.isCounted ||
          keyword == .givenAbility ||
          keyword == .moreAttributes ||
          keyword.isOfLeader && type != .leader) {
        throw ArgumentError.value(
          keyword.name,
          'keywords',
          'Cannot be printed on this card, because it would do nothing.',
        );
      }
    }
    _checkAbilities(cleanId, type, abilities);
    return CardDefinition._(
      id: cleanId,
      baseCardId: normalizeBaseCardId(cleanId),
      name: cleanName,
      type: type,
      colors: Set.unmodifiable(colors),
      cost: cost,
      power: power,
      life: life,
      counter: counter,
      attributes: Set.unmodifiable(attributes),
      traits: List.unmodifiable(traits),
      keywords: Set.unmodifiable(keywords),
      effectText: effectText,
      triggerText: triggerText,
      abilities: List.unmodifiable(abilities),
      imagePath: imagePath,
      setCode: setCode.isEmpty ? _inferSetCode(cleanId) : setCode,
      rarity: rarity,
      isUnfinished: isUnfinished,
      changes: changes,
    );
  }

  CardDefinition._({
    required this.id,
    required this.baseCardId,
    required this.name,
    required this.type,
    required this.colors,
    required this.cost,
    required this.power,
    required this.life,
    required this.counter,
    required this.attributes,
    required this.traits,
    required this.keywords,
    required this.effectText,
    required this.triggerText,
    required this.abilities,
    required this.imagePath,
    required this.setCode,
    required this.rarity,
    required this.isUnfinished,
    this.changes,
  });

  /// Decodes what [toWholeJson] made.
  factory CardDefinition.fromWholeJson(Map<String, Object?> json) {
    final card = CardDefinition.fromJson(json);
    return switch (json['changes']) {
      final Map<Object?, Object?> changes => card._withChanges(
        CardChanges._fromJson(_castMap(changes)),
      ),
      _ => card,
    };
  }

  /// Decodes a [CardDefinition] from an external card pack JSON object.
  factory CardDefinition.fromJson(Map<String, Object?> json) {
    final rawColors = json['colors'];
    if (rawColors is! List) {
      throw ArgumentError.value(rawColors, 'colors', 'Expected List.');
    }
    return CardDefinition(
      id: _reqStr(json, 'id'),
      name: _reqStr(json, 'name'),
      type: CardType.fromName(_reqStr(json, 'type')),
      colors: {for (final c in rawColors) CardColor.fromName(c.toString())},
      cost: json['cost'] as int?,
      power: json['power'] as int?,
      life: json['life'] as int?,
      counter: (json['counter'] as int?) ?? 0,
      attributes: {
        for (final a in _optStrList(json, 'attributes'))
          CardAttribute.fromName(a),
      },
      traits: _optStrList(json, 'traits'),
      keywords: {
        for (final k in _optStrList(json, 'keywords')) CardKeyword.fromName(k),
      },
      effectText: (json['effectText'] as String?) ?? '',
      triggerText: (json['triggerText'] as String?) ?? '',
      abilities: [
        for (final raw in (json['abilities'] as List<Object?>?) ?? const [])
          CardAbility.fromJson(_castMap(raw)),
      ],
      imagePath: json['imagePath'] as String?,
      setCode: (json['setCode'] as String?) ?? '',
      rarity: switch (json['rarity']) {
        null => null,
        final name => CardRarity.fromName(name as String),
      },
      isUnfinished: (json['unfinished'] as bool?) ?? false,
    );
  }

  /// All keys that [CardDefinition.fromJson] reads.
  static const Set<String> jsonKeys = {
    'id', 'name', 'type', 'colors', 'cost', 'power', 'life', 'counter', //
    'attributes', 'traits', 'keywords', 'effectText', 'triggerText',
    'abilities', 'imagePath', 'setCode', 'rarity', 'unfinished',
  };

  /// Unique printing ID (e.g. `SET01-001` or `SET01-001_p1`).
  final String id;

  /// Base card number used for 4-copy deck limits (e.g. `SET01-001`).
  final String baseCardId;

  /// Display title of the card.
  final String name;

  /// Leader, Character, Event, or Stage.
  final CardType type;

  /// One or two colors printed on the card.
  final Set<CardColor> colors;

  /// Energy cost to play (null for Leaders).
  final int? cost;

  /// Base combat power (Leaders and Characters).
  final int? power;

  /// Starting Life total (Leaders only).
  final int? life;

  /// Printed Character Counter value (0, 1000, or 2000).
  final int counter;

  /// Printed combat attributes.
  final Set<CardAttribute> attributes;

  /// Printed faction / crew traits (e.g. `Vanguard`, `Corsair`).
  final List<String> traits;

  /// Native engine keywords.
  final Set<CardKeyword> keywords;

  /// Human-readable effect rules text.
  final String effectText;

  /// Human-readable Life Trigger text.
  final String triggerText;

  /// Declarative scripted abilities executed by the rules engine.
  final List<CardAbility> abilities;

  /// Optional relative artwork path resolved against the pack's image base URL.
  final String? imagePath;

  /// Expansion/set code (e.g. `EX01`, `EX01`, `SET01`).
  final String setCode;

  /// How hard it is to find, or `null` if its pack does not say, as for a card
  /// that is not in packs.
  final CardRarity? rarity;

  /// Whether the [abilities] leave out something that the card says. The table
  /// tells the players when it is played.
  final bool isUnfinished;

  /// What a voyage did to this card, or `null` if it is a normal one. Only for
  /// the screen: it is not part of [toJson].
  final CardChanges? changes;

  /// The part of [effectText] that is not from an upgrade.
  String get ownText => changes?.ownText ?? effectText;

  /// The part of [effectText] that is from upgrades. A text that took the place
  /// of the printed one is here, too.
  List<UpgradeNote> get upgradeNotes => changes?.notes ?? const [];

  /// The name of the upgrade that [ability] is from, or `null` if it is the
  /// card's own.
  String? upgradeOf(CardAbility ability) => changes?.abilityNames[ability.id];

  /// This card as one that only voyages have, with the picture of [pictured] if
  /// it borrows one, or a bare one of its own if [isBare].
  CardDefinition asCustom({CardDefinition? pictured, bool isBare = false}) =>
      _withChanges(CardChanges(pictured: pictured, isBare: isBare));

  CardDefinition _withChanges(CardChanges changes) => CardDefinition._(
    id: id,
    baseCardId: baseCardId,
    name: name,
    type: type,
    colors: colors,
    cost: cost,
    power: power,
    life: life,
    counter: counter,
    attributes: attributes,
    traits: traits,
    keywords: keywords,
    effectText: effectText,
    triggerText: triggerText,
    abilities: abilities,
    imagePath: imagePath,
    setCode: setCode,
    rarity: rarity,
    isUnfinished: isUnfinished,
    changes: changes,
  );

  /// The [id] without the upgrades of a voyage: `EX01-003` for
  /// `EX01-003+SHARP`.
  late final String printedId = id.split('+').first;

  /// The [name] and the [printedId], because many cards have the same name.
  late final String nameWithId = '$name ($printedId)';

  /// Its [name], and those that it has, too.
  late final List<String> names = List.unmodifiable([
    name,
    for (final rule in rules)
      if (rule is AlsoNamedEffect) ...rule.names,
  ]);

  /// The rules that this card brings along, whatever happens in a match.
  Iterable<CardRuleEffect> get rules => abilities
      .expand((ability) => ability.effects)
      .whereType<CardRuleEffect>();

  /// Whether the deck of this Leader may hold [card], whatever its colors.
  bool allowsInDeck(CardDefinition card) => rules
      .whereType<DeckLimitEffect>()
      .every((limit) => card._isPrintedAs(limit.filter) != limit.without);

  bool _isPrintedAs(TargetFilter filter) =>
      fits(filter) &&
      _isWithin(power, filter.minBasePower, filter.maxBasePower) &&
      (filter.anyOf.isEmpty || filter.anyOf.any(_isPrintedAs));

  static bool _isWithin(int? value, int? min, int? max) =>
      min == null && max == null ||
      value != null && value >= (min ?? value) && value <= (max ?? value);

  /// Whether what is printed here fits that part of [filter] that no effect
  /// can change.
  bool fits(
    TargetFilter filter, {
    Set<CardAttribute> moreAttributes = const {},
  }) {
    if (filter.cardTypes.isNotEmpty && !filter.cardTypes.contains(type) ||
        filter.requiredColor != null &&
            !colors.contains(filter.requiredColor) ||
        filter.requiredTrait != null &&
            !traits.contains(filter.requiredTrait) ||
        filter.anyTraits.isNotEmpty && !traits.any(filter.anyTraits.contains) ||
        filter.names.isNotEmpty && !names.any(filter.names.contains) ||
        filter.excludedNames.isNotEmpty &&
            names.any(filter.excludedNames.contains) ||
        filter.withoutColors.isNotEmpty &&
            filter.withoutColors.any(colors.contains) ||
        filter.requiredAttribute != null &&
            !attributes.contains(filter.requiredAttribute) &&
            !moreAttributes.contains(filter.requiredAttribute) ||
        filter.hasLifeTrigger != null &&
            hasLifeTrigger != filter.hasLifeTrigger ||
        filter.withoutEffect && hasEffect ||
        filter.withoutCounter && counter > 0 ||
        filter.withoutTrigger != null &&
            abilitiesFor(filter.withoutTrigger!).isNotEmpty ||
        filter.withoutAttribute != null &&
            (attributes.contains(filter.withoutAttribute) ||
                moreAttributes.contains(filter.withoutAttribute)) ||
        filter.multicolored && colors.length < 2) {
      return false;
    }
    if (filter.traitContains case final text? when !_hasTraitWith(text)) {
      return false;
    }
    if (filter.withoutTraitContains case final text? when _hasTraitWith(text)) {
      return false;
    }
    return _isWithin(cost, filter.minBaseCost, filter.maxBaseCost);
  }

  bool _hasTraitWith(String text) => traits.any((t) => t.contains(text));

  /// Whether a deck can have as many copies as fit.
  bool get isUnlimited => rules.any((e) => e is AnyNumberInDeckEffect);

  /// Whether this card has non-empty rules text but no automated ability script.
  bool get isUnscripted =>
      effectText.trim().isNotEmpty && abilities.isEmpty && keywords.isEmpty;

  /// Whether this card may do something when it is lost as Life.
  late final bool hasLifeTrigger =
      triggerText.trim().isNotEmpty || abilitiesFor(.lifeTrigger).isNotEmpty;

  /// Whether this card has any rules text besides a life trigger.
  late final bool hasEffect =
      effectText.trim().isNotEmpty ||
      keywords.isNotEmpty ||
      abilities.any((a) => a.trigger != .lifeTrigger);

  /// The [keywords], and what the card gives itself all the time because its
  /// own text says so, without any condition. Nobody has to tell a player about
  /// these.
  Set<CardKeyword> get ownKeywords => {
    ...keywords,
    for (final ability in abilitiesFor(.continuous))
      if (ability.conditions.isEmpty && ability.energyRequired == 0)
        for (final effect in ability.effects)
          if (effect
              case GrantKeywordEffect(
                :final target,
                :final keyword,
                against: null,
              )
              when target.onlySelf && target.isWithoutLimits)
            keyword,
  };

  /// Returns whether this card has [keyword].
  bool hasKeyword(CardKeyword keyword) => _hasKeyword[keyword.index];

  /// [keywords] by position, because a bot asks for them millions of times.
  late final List<bool> _hasKeyword = [
    for (final keyword in CardKeyword.values) keywords.contains(keyword),
  ];

  /// Whether any ability on this card matches [trigger].
  bool hasAbilityFor(AbilityTrigger trigger) {
    for (final ability in abilities) {
      if (ability.trigger == trigger || ability.orTrigger == trigger) {
        return true;
      }
    }
    return false;
  }

  /// Returns all abilities on this card matching [trigger].
  List<CardAbility> abilitiesFor(AbilityTrigger trigger) => abilities.isEmpty
      ? const []
      : _abilitiesFor[trigger.index] ??= List.unmodifiable([
          for (final ability in abilities) ...[
            if (ability.trigger == trigger) ability,
            if (ability.orTrigger == trigger) ?ability.other,
          ],
        ]);

  /// What [abilitiesFor] has found, by the position of the trigger. A bot asks
  /// for it millions of times.
  late final List<List<CardAbility>?> _abilitiesFor = List.filled(
    AbilityTrigger.values.length,
    null,
  );

  /// The abilities that count all the time.
  late final List<CardAbility> continuousAbilities = List.unmodifiable(
    abilities.where((ability) => ability.trigger == .continuous),
  );

  /// [continuousAbilities] by the position of the [ContinuousStep] in which
  /// they count. One that changes costs and something else is in two of them.
  late final List<List<CardAbility>> continuousBySteps = [
    for (final step in ContinuousStep.values)
      List.unmodifiable(
        continuousAbilities.where((a) => _continuousSteps(a).contains(step)),
      ),
  ];

  static Set<ContinuousStep> _continuousSteps(CardAbility ability) {
    final effects = ability.effects;
    if (effects.any((e) => e is GrantKeywordEffect && e.keyword == .silenced)) {
      return const {.silencing};
    }
    final bases = effects.whereType<SetBasePowerEffect>();
    final changesPower =
        bases.isNotEmpty || effects.any((e) => e is ModifyPowerEffect);
    return {
      if (effects.any((e) => e is ModifyCostEffect)) .costs,
      if (changesPower && _asksForPower(ability))
        .powerByPower
      else if (bases.isNotEmpty)
        if (bases.any((e) => e.sameAs != null)) .sameBasePower else .basePower
      else if (changesPower)
        .power
      else if (effects.any((e) => e is! ModifyCostEffect))
        .others,
    };
  }

  static bool _asksForPower(CardAbility ability) =>
      _flatten(ability.conditions).any(
        (c) => switch (c) {
          MatchingCardsCondition(:final filter) ||
          OnlyMatchingCondition(:final filter) => filter.asksForPower,
          _ => false,
        },
      ) ||
      ability.effects.any(
        (e) =>
            (_reach(e)?.$2.asksForPower ?? false) ||
            switch (e) {
              ModifyPowerEffect(per: Per(:final filter?)) ||
              ModifyCostEffect(per: Per(:final filter?)) => filter.asksForPower,
              SetBasePowerEffect(:final sameAs?, :final ofBase) =>
                !ofBase || sameAs.asksForPower,
              _ => false,
            },
      );

  /// [conditions] and those within them.
  static Iterable<AbilityCondition> _flatten(
    List<AbilityCondition> conditions,
  ) => conditions.expand(
    (c) => [c, if (c is AnyOfCondition) ..._flatten(c.conditions)],
  );

  /// Refuses abilities that the engine could only play wrong.
  static void _checkAbilities(
    String cardId,
    CardType type,
    List<CardAbility> abilities,
  ) {
    final ids = <String>{};
    for (final ability in _eachStart(abilities)) {
      Never refuse(String problem) => throw ArgumentError.value(
        ability.id,
        'abilities',
        'Ability "${ability.id}" of card "$cardId" $problem',
      );
      if (ability.id == CardAbility.idOfRules) {
        refuse('needs another id, because that one stands for the rules.');
      }
      if (abilities.contains(ability) && !ids.add(ability.id)) {
        refuse('has the same id as another one of that card.');
      }
      for (final condition in _flatten([
        ...ability.conditions,
        for (final effect in allSteps(ability.effects))
          if (effect is ConditionalEffect) ...effect.conditions,
      ])) {
        switch (condition) {
          case MatchingCardsCondition(:final filter) ||
                  OnlyMatchingCondition(:final filter)
              when filter.zones.any(
                (z) => z == .hand || z == .life || z == .deckTop,
              ):
            refuse('has a condition on cards that players cannot see.');
          case TurnCondition(min: null, max: null) ||
              CountCondition(min: null, max: null) ||
              CompareCountCondition(minDifference: null, maxDifference: null):
            refuse('has a condition without a limit.');
          case HappenedThisTurnCondition(
                what: .battledCharacter,
                :final owner,
                :final minBaseCost,
              )
              when type == .event ||
                  type == .stage ||
                  owner != .self ||
                  minBaseCost != 0:
            refuse('asks who the card itself has battled, and nothing else.');
          case AnyOfCondition(conditions: []):
            refuse('has a choice of conditions without any.');
          case PlayedThisTurnCondition()
              when type == .event ||
                  type == .leader ||
                  ability.effects.any((e) => _reach(e)?.$2.zone == .hand) ||
                  ability.trigger == .onKO ||
                  ability.trigger == .counter ||
                  ability.trigger == .lifeTrigger:
            refuse('asks when the card was played, but it is not in play.');
          default:
            break;
        }
      }
      if ((type == .leader || type == .event) &&
          ability.costs.any((cost) => cost is TrashSelfCost)) {
        refuse('cannot be paid by trashing this card.');
      }
      if (bindingProblem(ability.toJson()) ??
              togetherProblem(ability.toJson()) ??
              _reactionProblem(type, ability)
          case final problem?) {
        refuse(problem);
      }
      if (ability.costs.any(
            (c) => switch (c) {
              RestEnergyCost(:final orMore) => orMore,
              CardsCost(:final orEnergy, :final orMore) => orEnergy && orMore,
              _ => false,
            },
          ) &&
          ability.costs.any(
            (c) => switch (c) {
              ReturnEnergyCost() || AttachEnergyCost() => true,
              RestEnergyCost(:final orMore) => !orMore,
              CardsCost(:final orEnergy) => orEnergy,
              _ => false,
            },
          )) {
        refuse('rests any number of Energy, and pays with Energy again.');
      }
      if (ability.costs.any(
        (c) =>
            c is CardsCost &&
            c.orMore &&
            (c.kind == .modifyPower ||
                c.target.zones.any((z) => z == .life || z == .deckTop)),
      )) {
        refuse('cannot have "orMore" with that cost.');
      }
      if (ability.costs.any(
        (c) => c is CardsCost && c.faceUp && !(c.to?.isLife ?? false),
      )) {
        refuse('can only have "faceUp" for cards that go to Life.');
      }
      if (ability.costs.any(
        (c) => switch (c) {
          RestEnergyCost(:final amount, orMore: true) => amount < 1,
          TrashFromHandCost(:final count, orMore: true) => count < 1,
          CardsCost(:final count, orMore: true) => count < 1,
          _ => false,
        },
      )) {
        refuse('cannot pay "orMore" than nothing.');
      }
      if (ability.costs.whereType<ReturnEnergyCost>().length > 1) {
        refuse('has two costs that return Energy.');
      }
      if (ability.costs.any(
        (c) => c is ReturnEnergyCost && c.orMore && c.activeOnly,
      )) {
        refuse('cannot have "orMore" together with "activeOnly".');
      }
      if (ability.costs.any((c) => c is ReturnEnergyCost && c.detaches) &&
          ability.costs.any(
            (c) =>
                c is TrashSelfCost ||
                c is CardsCost &&
                    c.kind != .restCards &&
                    c.kind != .modifyPower &&
                    c.target.zones.any((z) => z.isInPlay),
          )) {
        refuse('takes Energy from cards that could leave play to pay, too.');
      }
      if (ability.costs.any(
        (c) => c is ReturnEnergyCost && c.detaches && c.amount < 1,
      )) {
        refuse('takes no Energy from cards.');
      }
      final orEnergy = ability.costs.where((c) => c is CardsCost && c.orEnergy);
      if (orEnergy.length > 1 ||
          orEnergy.isNotEmpty &&
              ability.costs.any((c) => c is ReturnEnergyCost)) {
        refuse('has two costs that need the same Energy.');
      }
      if (ability.costs.any(
        (c) => c is CardsCost && c.orEnergy && c.kind != .restCards,
      )) {
        refuse('can only have "orEnergy" to rest cards.');
      }
      final attached = ability.costs.whereType<AttachEnergyCost>();
      if (attached.isNotEmpty) {
        final target = attached.first.step.target;
        if (target.owner == .any) {
          refuse('pays with Energy, so it needs one "owner".');
        }
        if (ability.costs.any((c) => c is RestSelfCost) &&
            [target, ...target.anyOf].any((f) => f.mustBeActive)) {
          refuse('attaches Energy to an active card, and rests itself to pay.');
        }
        if (ability.costs.any(
          (c) => switch (c) {
            AttachEnergyCost() => attached.length > 1,
            ReturnEnergyCost() => true,
            TrashSelfCost() => attached.first.step.from == .attachedEnergy,
            CardsCost(:final target) => target.zones.any((z) => z.isInPlay),
            _ => false,
          },
        )) {
          refuse(
            'attaches Energy as a cost, and has another cost that could '
            'take that Energy or the card away.',
          );
        }
        if (_effectProblem(abilities, ability, attached.single.step)
            case final problem?) {
          refuse(problem);
        }
      }
      if (ability.costs.any((c) => c is TurnLifeCost && c.orBottom) &&
          ability.costs.any(
            (c) => switch (c) {
              CardsCost(step: MoveCardsEffect(:final to)) => to.isLife,
              _ => false,
            },
          )) {
        refuse('turns a Life card to pay, and puts another one there.');
      }
      final paidFrom = <TargetZone>{};
      for (final cost in ability.costs) {
        final (step, zones) = switch (cost) {
          TrashFromHandCost() => (null, const {TargetZone.hand}),
          CardsCost(:final step) => (step, _placesOf(step.target)),
          TakeLifeCost() ||
          TrashLifeCost() ||
          TurnLifeCost() => (null, const {TargetZone.life}),
          _ => (null, const <TargetZone>{}),
        };
        for (final zone in zones) {
          // One choice could take the cards that the next one needs.
          if (!paidFrom.add(zone)) {
            refuse('has two costs that need cards from one place.');
          }
        }
        if (step != null) {
          if (_effectProblem(abilities, ability, step) case final problem?) {
            refuse(problem);
          }
          if (step.target.zones.contains(TargetZone.trash) &&
              !step.target.excludeSelf) {
            refuse('is paid from the trash, so it needs "excludeSelf".');
          }
          // Cards in play can be moved or rested for either player.
          if (step.target.owner != .self &&
              !((step is MoveCardsEffect ||
                      step is RestTargetEffect && !step.orEnergy) &&
                  _isInPlay(step.target))) {
            refuse("can only be paid with its player's own cards.");
          }
          if (step is ModifyPowerEffect &&
              (!_isInPlay(step.target) || step.duration == .continuous)) {
            refuse(
              'changes power as a cost, so the cards must be in play, and it '
              'needs an end.',
            );
          }
          if (step is RestTargetEffect &&
              (!step.target.mustBeActive || !_isInPlay(step.target))) {
            refuse(
              'rests cards as a cost, so they must be in play, and it needs '
              '"mustBeActive".',
            );
          }
        }
      }
      for (final cost in ability.costs) {
        if (cost case TrashFromHandCost(filter: final filter?)
            when filter.zone != .hand ||
                filter.orZone != null ||
                filter.owner != .self) {
          refuse("can only trash cards from its player's own hand.");
        }
      }
      for (final effect in allSteps(ability.effects)) {
        if (_effectProblem(abilities, ability, effect) case final problem?) {
          refuse(problem);
        }
        if (effect case GrantKeywordEffect(ability: final given?)) {
          // It works as if it was printed on the Leader.
          _checkAbilities(cardId, .leader, [given]);
        }
      }
      if (ability.trigger == .continuous) {
        if (_continuousProblem(type, ability) case final problem?) {
          refuse('is continuous, so it $problem');
        }
      } else if (allSteps(ability.effects)
          .any((e) => _reach(e)?.$1 == .continuous || e is CardRuleEffect)) {
        refuse('needs a duration for its effects.');
      }
    }
  }

  /// How long and where [effect] changes cards, if it does.
  static (ModifierDuration, TargetFilter)? _reach(EffectStep effect) =>
      switch (effect) {
        ModifyPowerEffect(:final duration, :final target) ||
        SetBasePowerEffect(:final duration, :final target) ||
        ModifyCostEffect(:final duration, :final target) ||
        GrantKeywordEffect(
          :final duration,
          :final target,
        ) => (duration, target),
        ModifyCounterEffect(:final target) => (.continuous, target),
        _ => null,
      };

  /// [abilities], with those that have two triggers once for each.
  static Iterable<CardAbility> _eachStart(List<CardAbility> abilities) =>
      abilities.expand((ability) => [ability, ?ability.other]);

  /// Triggers that one and the same event can have both.
  static const _overlapping = [
    {AbilityTrigger.onCharacterKo, AbilityTrigger.onCharacterLeft},
    {AbilityTrigger.onOpponentAttack, AbilityTrigger.onAttacked},
  ];

  /// [steps] and those within them, also those of each option.
  static Iterable<EffectStep> allSteps(List<EffectStep> steps) => steps.expand(
    (e) => [
      e,
      if (e is ConditionalEffect) ...[
        ...allSteps(e.effects),
        ...allSteps(e.otherwise),
      ],
      if (e is ChooseOneEffect)
        for (final option in e.options) ...allSteps(option.effects),
      if (e is RevealTopDeckEffect) ...allSteps(e.effects),
      if (e is GuessTopDeckEffect) ...allSteps(e.effects),
      if (e is RevealHandEffect) ...allSteps(e.effects),
      if (e is PutOffEffect) ...allSteps(e.effects),
      if (e is OpponentDoesEffect) ...allSteps(e.effects),
      if (e is WithTargetEffect) ...allSteps(e.effects),
      if (e is PlayCardEffect) ...allSteps(e.then),
      if (e is MayDoEffect) ...[
        ...allSteps(e.effects),
        ...allSteps(e.ifDone),
        ...allSteps(e.otherwise),
      ],
    ],
  );

  static List<TargetZone> _partsOf(TargetZone zone) => switch (zone) {
    .leaderOrCharacter => const [.leader, .character],
    .field => const [.leader, .character, .field],
    _ => [zone],
  };

  /// Where the cards of [filter] can lie. Those in play have a place for each
  /// type; [TargetZone.field] stands for the stage.
  static Set<TargetZone> _placesOf(TargetFilter filter) => {
    for (final zone in filter.zones.expand(_partsOf))
      if (filter.cardTypes.isEmpty ||
          switch (zone) {
            .leader => filter.cardTypes.contains(CardType.leader),
            .character => filter.cardTypes.contains(CardType.character),
            .field => filter.cardTypes.contains(CardType.stage),
            _ => true,
          })
        zone,
  };

  static bool _isInPlay(TargetFilter target) =>
      target.zones.expand(_partsOf).every(_partsOf(TargetZone.field).contains);

  static bool _isPrintedOnly(TargetFilter filter) =>
      filter.zone == .deckTop &&
      filter.toJson().keys.every(
        const {
          'owner', 'zone', 'cardTypes', 'requiredTrait', 'requiredColor', //
          'anyTraits', 'names', 'excludedNames', 'requiredAttribute',
          'hasLifeTrigger', 'withoutEffect', 'traitContains', 'minBaseCost',
          'withoutCounter',
          'maxBaseCost', 'minBasePower', 'maxBasePower', 'multicolored',
          'anyOf',
        }.contains,
      ) &&
      filter.anyOf.every(_isPrintedOnly);

  static String? _effectProblem(
    List<CardAbility> abilities,
    CardAbility ability,
    EffectStep effect,
  ) {
    bool only(TargetFilter target, Set<TargetZone> zones) =>
        target.zones.every(zones.contains);
    return switch (effect) {
      TargetedEffect(:final minTargets, :final maxTargets)
          when minTargets < 0 || maxTargets < 1 || minTargets > maxTargets =>
        'has an effect with a wrong number of targets.',
      KoTargetEffect(:final target) ||
      KoAllEffect(:final target) ||
      BounceToHandEffect(:final target) ||
      BottomDeckEffect(:final target)
          when !only(target, const {.character, .leaderOrCharacter}) =>
        'can only do that to Characters; use moveCards for other cards.',
      ModifyPowerEffect(per: Per(:final every)) ||
      ModifyCostEffect(
        per: Per(:final every),
      ) when every < 1 => 'counts something "per" less than one.',
      ModifyPowerEffect(per: Per(:final filter?)) ||
      ModifyCostEffect(per: Per(:final filter?))
          when filter.zones.any(
            (z) => z == .hand || z == .life || z == .deckTop,
          ) =>
        'counts cards that players cannot see.',
      ModifyPowerEffect(isPerTarget: true, duration: .continuous) ||
      ModifyCostEffect(per: Per(known: .attachedToTarget)) ||
      DrawCardsEffect(per: Per(known: .attachedToTarget)) ||
      DrawThenTrashEffect(
        per: Per(known: .attachedToTarget),
      ) => 'can only use "attachedToTarget" to change power for a while.',
      ReturnEnergyEffect(downToOpponent: true, :final orMore) when orMore =>
        'cannot have "orMore" together with "downTo".',
      PutOffEffect(:final effects)
          when effects.isEmpty ||
              allSteps(effects)
                  .any((e) => e is PutOffEffect || e is UseAbilityEffect) =>
        'cannot put that off.',
      PutOffEffect(at: .atEndOfBattle)
          when !_eachStart([ability]).every(
            (a) => const {
              AbilityTrigger.whenAttacking,
              AbilityTrigger.onOpponentAttack,
              AbilityTrigger.onAttacked,
              AbilityTrigger.onBlock,
              AbilityTrigger.onBattle,
              AbilityTrigger.counter,
            }.contains(a.trigger),
          ) =>
        'puts something off until the end of a battle that there is not.',
      OpponentDoesEffect(:final effects)
          when effects.isEmpty ||
              allSteps(effects).any(
                (e) =>
                    e is PutOffEffect ||
                    e is OpponentDoesEffect ||
                    e is UseAbilityEffect ||
                    e is TargetedEffect && e.target.onlySelf,
              ) =>
        'lets the opponent do what only its own player can.',
      UseLifeTriggerEffect(:final target)
          when target.owner != .self || !only(target, const {.hand}) =>
        "can only use the life trigger of a card in its player's own hand.",
      SearchTopDeckEffect(orTrash: true, :final lookCount, :final play)
          when lookCount != null || !play =>
        'can only have "orTrash" to play cards of the whole deck.',
      SearchTopDeckEffect(:final filter, :final play)
          when filter.differentNames && !play =>
        'can only ask for different names of cards that it plays.',
      ReturnEnergyEffect(detaches: true) =>
        'can take Energy from cards only as a cost.',
      DealDamageEffect(isCertain: true) =>
        'has "isCertain", which only the engine sets.',
      AlsoNamedEffect(:final names) when names.isEmpty => 'has no names.',
      GuessTopDeckEffect(:final owner, :final effects, :final cost)
          when owner == .any || effects.isEmpty || cost != null =>
        'needs one "owner" and "effects". Only the engine sets the "cost".',
      ModifyCounterEffect(delta: 0, value: null) =>
        'needs a "delta" or a "value" for the Counter.',
      ModifyCounterEffect(:final target)
          when target.zone != .hand || ability.trigger != .continuous =>
        'changes a Counter, so it is "continuous", and the "target" is in the '
            'hand.',
      PayOrMoreEffect() ||
      RestEnergyCardsEffect(orMore: true) => 'has a part of the engine.',
      CountedEffect(upTo: true, :final count) when count < 1 =>
        'has "upTo", so it needs a "count" of one or more.',
      DrawCardsEffect(
        upTo: true,
        :final per,
        :final upToHand,
        :final perTriggerCard,
      )
          when per != null || upToHand != null || perTriggerCard =>
        'cannot have "upTo" together with "per", "upToHand", or '
            '"perTriggerCard".',
      AttachEnergyEffect(upTo: true, minTargets: > 0) =>
        'cannot have "minTargets" together with "upTo", which allows none.',
      WithTargetEffect(:final target, :final effects)
          when effects.isEmpty ||
              target.zones.any(
                (z) => z == .hand || z == .life || z == .deckTop,
              ) =>
        'needs "effects", and cards that both players see.',
      SearchTopDeckEffect(lookCount: null, :final rest)
          when rest != .deckBottom =>
        'shuffles the rest into the deck, so it cannot have "rest".',
      FaceUpLifeEffect(:final to)
          when !const {
            CardDestination.trash,
            CardDestination.deckTop,
            CardDestination.deckBottom,
          }.contains(to) =>
        'can only put these Life cards in the trash or the deck.',
      EnergyDeckEffect(:final size) when size < 1 =>
        'needs one or more Energy cards.',
      DeckLimitEffect(:final filter) when !_isPrintedOnly(filter) =>
        'can only look at what is printed on the cards of a deck.',
      GrantKeywordEffect(:final attribute, :final keyword, :final duration)
          when (attribute != null) != (keyword == .moreAttributes) ||
              attribute != null && duration == .continuous =>
        'needs "attribute" for "moreAttributes", for a while, and for no other '
            'keyword.',
      GrantKeywordEffect(:final keyword, :final target)
          when keyword.isOfLeader && !only(target, const {.leader}) =>
        'gives a keyword that only a Leader can have.',
      GrantKeywordEffect(:final keyword, :final target)
          when keyword == .notPlayedByEffects &&
              !(only(target, const {.hand}) && target.onlySelf) =>
        'can only keep itself from being played by effects, in hand.',
      GrantKeywordEffect(:final keyword, :final count, :final duration)
          when keyword.isCounted != (count != null) ||
              count != null && (count < 1 || duration == .continuous) =>
        'needs a "count" for this keyword, for a while, or cannot have one.',
      GrantKeywordEffect(:final keyword, :final ability, :final duration)
          when (keyword == .givenAbility) != (ability != null) ||
              ability != null &&
                  (duration == .continuous ||
                      ability.trigger != .insteadOfKo) =>
        'needs an "ability" for "givenAbility", for a while. It can only be '
            'about what happens instead of a K.O.',
      GrantKeywordEffect(orEnergy: true, :final keyword, :final target)
          when keyword != .staysRested ||
              target.owner == .any ||
              effect.allTargets ||
              effect.duration == .continuous =>
        'can only have "orEnergy" with "staysRested", for one owner, and '
            'without "allTargets".',
      GrantKeywordEffect(keyword: .cheaperNextPlay, :final against)
          when effect.target.owner != .self ||
              against == null ||
              against.cardTypes.contains(CardType.event) ||
              !only(against, const {.hand}) ||
              against.owner != .self ||
              against.onlySelf =>
        'needs its own Leader, and to say "against" which cards in hand are '
            'cheaper. Events are not played in this way.',
      GrantKeywordEffect(keyword: .cheaperNextPlay) => null,
      GrantKeywordEffect(against: _?, :final keyword)
          when !const {
            CardKeyword.battleProof,
            CardKeyword.koProof,
            CardKeyword.cannotAttack,
          }.contains(keyword) =>
        'can only have "against" with "battleProof", "koProof", or '
            '"cannotAttack".',
      GrantKeywordEffect(:final against?)
          when !only(against, const {
                .leader,
                .character,
                .leaderOrCharacter,
              }) ||
              against.cardTypes.contains(CardType.event) ||
              against.cardTypes.contains(CardType.stage) =>
        'is "against" cards that are not a Leader or a Character.',
      ForbidEffect(duration: .continuous) =>
        'forbids something without an end.',
      ForbidEffect(what: .play, :final filter?)
          when !only(filter, const {.hand}) || filter.onlySelf =>
        'forbids to play cards, so its "filter" needs the zone "hand".',
      ForbidEffect(what: .block, :final filter?)
          when !only(filter, const {.character}) || filter.onlySelf =>
        'forbids to block, so its "filter" needs the zone "character".',
      RestTargetEffect(:final target, orEnergy: true)
          when target.owner == .any || effect.allTargets =>
        'has "orEnergy", so it needs one owner, and no "allTargets".',
      RestEnergyCardsEffect(owner: .any) || ReturnEnergyEffect(owner: .any) =>
        'does something to Energy, so it needs one owner.',
      TrashDownToEffect(:final count, :final owner)
          when count < 0 || owner == .any =>
        'needs one owner, and how many cards are left.',
      ReturnEnergyEffect(orMore: true, activeOnly: true) =>
        'cannot have "orMore" together with "activeOnly".',
      DrawCardsEffect(owner: .any) ||
      AddEnergyEffect(owner: .any) => 'needs one owner.',
      DrawCardsEffect(
        :final upToHand,
        :final perTriggerCard,
        :final owner,
        :final per,
      )
          when (upToHand != null || perTriggerCard) &&
              (owner != .self || per != null) =>
        'cannot have "owner" or "per" together with "upToHand" or '
            '"perTriggerCard".',
      DrawCardsEffect(per: Per(:final every)) ||
      DrawThenTrashEffect(
        per: Per(:final every),
      ) when every < 1 => 'counts something "per" less than one.',
      DrawCardsEffect(per: Per(:final filter?)) ||
      DrawThenTrashEffect(per: Per(:final filter?))
          when filter.zones.any(
            (z) => z == .hand || z == .life || z == .deckTop,
          ) =>
        'counts cards that players cannot see.',
      ModifyPowerEffect(value: _?, :final duration) ||
      ModifyCostEffect(value: _?, :final duration)
          when duration == .continuous =>
        'sets a number at one moment, so it cannot be "continuous".',
      MoveCardsEffect(to: .deckShuffled) when effect.fromPile =>
        'cannot shuffle the cards of a pile into the deck.',
      DrawCardsEffect(:final upToHand?, :final perTriggerCard)
          when perTriggerCard || upToHand < 1 =>
        'can only draw up to one or more cards, and not for each card, too.',
      SetBasePowerEffect(:final sameAs?)
          when !_isInPlay(sameAs) ||
              sameAs.cardTypes.contains(CardType.stage) =>
        'takes the power of a card that has none.',
      RevealFromHandEffect(:final target)
          when target.owner != .self || !only(target, const {.hand}) =>
        "can only show cards from its player's own hand.",
      SearchTopDeckEffect(:final maxPicks, :final rest)
          when maxPicks < 1 ||
              !const {
                CardDestination.deckTop,
                CardDestination.deckBottom,
                CardDestination.trash,
                CardDestination.deckTopOrBottom,
              }.contains(rest) =>
        'searches in a way that is not possible.',
      SearchTopDeckEffect(:final to, :final faceUp)
          when to != .hand && to != .trash && to != .lifeTop ||
              faceUp && to != .lifeTop =>
        'can only take cards to the hand, to play, to the trash, or to '
            '"lifeTop", and only there "faceUp".',
      AttachRestedEnergyEffect(
        :final count,
        :final maxTargets,
        :final target,
        :final allTargets,
        :final upTo,
      )
          when count < 1 ||
              maxTargets < 1 ||
              !const {
                TargetZone.leader,
                TargetZone.character,
              }.containsAll(_placesOf(target)) ||
              (maxTargets > 1 || allTargets || upTo) && target.owner != .self =>
        "gives Energy to its player's own cards, one or more to each Leader or "
            'Character.',
      SearchTopDeckEffect(play: false, rested: true) =>
        'can only have "rested" for cards that come into play.',
      RevealTopDeckEffect(:final to?)
          when to.ends != null || to == .deckTop || to == .deckShuffled =>
        'cannot move a revealed card there.',
      ArrangeCardsEffect(atBottom: true) =>
        'has "atBottom", which only the engine sets.',
      ArrangeCardsEffect(
        life: false,
        :final owner,
        :final count,
        :final staysOnTop,
      )
          when owner == .any ||
              owner == .opponent && (count != 1 || !staysOnTop) =>
        "can only arrange its player's own deck, or look at the top card of "
            'the other one with "count" 1 and "to" "deckTop".',
      DealDamageEffect(:final owner, :final count)
          when owner == .any || count < 1 =>
        'needs one owner, and one or more damage.',
      RevealHandEffect(
        :final owner,
        :final count,
        :final filter,
        :final effects,
      )
          when owner == .any ||
              count != null && count < 1 ||
              (filter == null) != effects.isEmpty =>
        'needs one owner, and a "filter" together with "effects".',
      SwapBasePowerEffect(:final first, :final second, :final duration)
          when duration == .continuous ||
              !_isInPlay(first) ||
              !_isInPlay(second) =>
        'swaps the power of two cards in play, so it needs a duration.',
      ArrangeCardsEffect(firstToDeck: true, :final owner) when owner != .self =>
        "can only put one of its player's own Life cards on the deck.",
      ArrangeCardsEffect(:final count?) when count < 1 => 'arranges no cards.',
      AttachEnergyEffect(targetId: _?) ||
      AttachEnergyEffect(sourceId: _?) ||
      AttachEnergyEffect(isRest: true) =>
        'has "targetId", "sourceId", or "isRest", which only the engine sets.',
      MoveCardsEffect(fromBottom: true) || TurnLifeEffect(fromBottom: true) =>
        'has "fromBottom", which only the engine sets.',
      AttachEnergyEffect(
        :final target,
        :final count,
        :final from,
        :final owner,
        :final minTargets,
      )
          when count < 1 ||
              minTargets < 0 ||
              minTargets > 1 ||
              target.owner != owner ||
              !only(target, const {.leader, .character, .leaderOrCharacter}) ||
              !const {
                null,
                Countable.activeEnergy,
                Countable.restedEnergy,
                Countable.attachedEnergy,
              }.contains(from) =>
        'can only attach Energy to a Leader or Character of its player.',
      RedirectAttackEffect(:final target)
          when target.owner != .self ||
              !only(target, const {.leader, .character, .leaderOrCharacter}) =>
        "can only turn an attack to its player's own Leader or Characters.",
      ActivateEventEffect(:final target)
          when target.owner != .self || !only(target, const {.hand, .trash}) =>
        "can only use Events from its player's own hand or trash.",
      RevealTopDeckEffect(life: true, :final effects) when effects.isEmpty =>
        'shows a Life card, but has no "effects".',
      TurnLifeEffect(all: true, orBottom: true) =>
        'turns all Life cards, so it cannot have "orBottom".',
      MoveCardsEffect(
        byChance: true,
        :final target,
        :final to,
        :final allTargets,
      )
          when target.owner == .any ||
              target.toJson().length > 2 ||
              target.zone != .hand ||
              to.ends != null ||
              allTargets =>
        'can only take cards of one hand by chance, whatever they are, and '
            'put them in one place.',
      MoveCardsEffect(chosenId: _?) =>
        'has "chosenId", which only the engine sets.',
      MoveCardsEffect(:final faceUp, :final to) when faceUp && !to.isLife =>
        'can only have "faceUp" for cards that go to Life.',
      MoveCardsEffect(:final target, :final byOpponent)
          when byOpponent && target.owner != .opponent =>
        'lets the opponent choose among cards that are not theirs.',
      MoveCardsEffect(
        :final target,
        :final to,
        :final minTargets,
        :final maxTargets,
        :final byOpponent,
        :final allTargets,
      )
          when effect.fromPile =>
        target.owner == .any || target.toJson().length > 2
            ? 'takes the next cards of a pile, so its target can only be an '
                  '"owner" and a "zone".'
            : minTargets != 0 && minTargets != maxTargets
            ? 'takes the next cards of a pile, so "minTargets" is 0 or the same '
                  'as "maxTargets".'
            : byOpponent || allTargets || target.zone == .life && to.isLife
            ? 'cannot move the cards of a pile that way.'
            : null,
      MoveCardsEffect(orBottom: true) =>
        'can only have "orBottom" for the cards of a pile.',
      MoveCardsEffect(
        :final target,
        :final byOpponent,
        :final byChance,
        :final allTargets,
      )
          when !only(target, const {.hand, .trash, .character, .field}) ||
              target.zones.contains(TargetZone.hand) &&
                  target.owner != .self &&
                  !byOpponent &&
                  !byChance &&
                  // A whole hand needs no look at it.
                  !(allTargets && target.toJson().length == 2) =>
        'cannot move cards from that zone.',
      ChooseOneEffect(:final options)
          when options.length < 2 ||
              {for (final option in options) option.label}.length <
                  options.length =>
        'needs two or more options with different labels.',
      MayDoEffect(:final effects) when effects.isEmpty =>
        'has nothing that its player may do.',
      MayDoEffect(:final effects, isStrict: true) when !_areApart(effects) =>
        'has "ifDone" or "otherwise", so the effects before it cannot need the '
            'same things.',
      MayDoEffect(:final effects, isStrict: true)
          when effects.any(
            (e) =>
                switch (e) {
                  TargetedEffect(:final minTargets) ||
                  AttachEnergyEffect(:final minTargets) => minTargets == 0,
                  _ => false,
                } ||
                e is CountedEffect && e.upTo,
          ) =>
        'has "ifDone" or "otherwise", so what comes before it needs '
            '"minTargets", and no "upTo".',
      MayDoEffect(:final effects, isStrict: true)
          when effects.any((e) => _needs(e).isEmpty) =>
        'has "ifDone" or "otherwise" after an effect that cannot tell if it is done.',
      TurnLifeEffect(:final count) when count < 1 => 'turns no Life cards.',
      PlayCardEffect(:final target, :final chosenId)
          when chosenId != null ||
              target.owner != .self ||
              !only(target, const {.hand, .trash}) &&
                  !(target.chosen &&
                      (only(target, const {.life}) ||
                          only(target, const {.deckTop}))) =>
        "can play cards only from its player's own hand or trash, or the one "
            'that "revealTopLife" or "revealTopDeck" shows.',
      UseAbilityEffect(:final trigger)
          when trigger == ability.trigger ||
              trigger == .continuous ||
              trigger == .lifeTrigger ||
              trigger.replaces ||
              trigger.needsWatch ||
              trigger.counts ||
              // The card has left play by then.
              (ability.trigger == .onKO || ability.trigger == .lifeTrigger) &&
                  trigger != .onPlay &&
                  trigger != .counter ||
              !_eachStart(abilities).any((a) => a.trigger == trigger) ||
              _eachStart(abilities).any(
                (a) =>
                    a.trigger == trigger &&
                    (allSteps(a.effects).any((e) => e is UseAbilityEffect) ||
                        !a.oncePerTurn && _usesTrashedEvent(a)),
              ) =>
        'cannot use an ability with that trigger.',
      ConditionalEffect(:final conditions) when conditions.isEmpty =>
        'has a condition that is missing.',
      _ => null,
    };
  }

  /// What [effect] uses up or changes to be done in full: zones, or
  /// [Countable.energy]. Empty if nobody can tell that it is done.
  static Set<Object> _needs(EffectStep effect) => switch (effect) {
    RestTargetEffect(orEnergy: true, :final target) => {
      ...target.zones.expand(_partsOf),
      Countable.energy,
    },
    MoveCardsEffect(:final target, :final to) when to.isLife => {
      ...target.zones.expand(_partsOf),
      TargetZone.life,
    },
    // Its own effects may need anything.
    WithTargetEffect() => const {},
    SwapBasePowerEffect() => const {},
    TargetedEffect(:final target) => target.zones.expand(_partsOf).toSet(),
    // Nobody knows before how much that will be.
    DrawThenTrashEffect(per: _?) || DrawCardsEffect(per: _?) => const {},
    DrawThenTrashEffect() => const {TargetZone.hand, TargetZone.deckTop},
    ReturnEnergyEffect() || RestEnergyCardsEffect() => const {Countable.energy},
    AttachEnergyEffect(:final target) => {
      ...target.zones.expand(_partsOf),
      Countable.energy,
    },
    DrawCardsEffect() => const {TargetZone.deckTop},
    RecoverLifeFromDeckEffect() => const {TargetZone.deckTop, TargetZone.life},
    TurnLifeEffect() => const {TargetZone.life},
    DealDamageEffect() => const {TargetZone.life, TargetZone.hand},
    _ => const {},
  };

  /// Whether each of [effects] leaves alone what the others need.
  static bool _areApart(List<EffectStep> effects) {
    final needed = <Object>{};
    return effects.every((e) => _needs(e).every(needed.add));
  }

  static bool _usesTrashedEvent(CardAbility ability) =>
      allSteps(ability.effects).any(
        (e) =>
            e is ActivateEventEffect &&
            e.target.zones.contains(TargetZone.trash),
      );

  static String? _reactionProblem(CardType type, CardAbility ability) {
    final trigger = ability.trigger;
    if (ability.orTrigger case final or?
        when or == trigger && ability.orBy.isEmpty ||
            !or.canBeOneOfTwo ||
            !trigger.canBeOneOfTwo ||
            _overlapping.any((o) => o.contains(or) && o.contains(trigger))) {
      return 'cannot have "orTrigger" with these two triggers.';
    }
    if (ability.orWatch != null && ability.orTrigger == null) {
      return 'has "orWatch" without "orTrigger".';
    }
    if (ability.orBy.isNotEmpty && ability.orTrigger == null) {
      return 'has "orBy" without "orTrigger".';
    }
    if (trigger == .onGameStart &&
        (type != .leader ||
            ability.optional ||
            ability.oncePerTurn ||
            ability.costs.isNotEmpty ||
            ability.conditions.isNotEmpty ||
            ability.energyRequired > 0 ||
            ability.effects.any(
              (e) =>
                  e is! SearchTopDeckEffect || !e.play || e.lookCount != null,
            ))) {
      return 'can only put cards from the deck of a Leader into play then.';
    }
    // The Event is back in the trash at once, so what it sets off could use it
    // again without an end.
    if (_usesTrashedEvent(ability) &&
        (type == .event ||
            !ability.oncePerTurn &&
                (trigger != .onPlay || ability.orTrigger != null))) {
      return 'uses an Event from the trash, so it cannot be on an Event, and '
          'has to be "onPlay" or "oncePerTurn".';
    }
    if (type == .event &&
        trigger.index >= AbilityTrigger.onOpponentAttack.index) {
      return 'never happens, because an Event is not in play.';
    }
    if (trigger.needsWatch && ability.watch == null) {
      return 'has to say with "watch" which cards it is about.';
    }
    if (ability.watch case final watch?) {
      if (!trigger.canWatch) {
        return 'cannot have "watch" with that trigger.';
      }
      final seen = switch (trigger) {
        .onEventPlayed || .onLifeTriggerUsed => const {TargetZone.trash},
        .onLifeLost => const {TargetZone.life},
        // An Event with an effect is in the trash by then.
        .onHandTrashed => const {
          TargetZone.leader,
          TargetZone.character,
          TargetZone.field,
          TargetZone.trash,
        },
        .onCharacterKo ||
        .onCharacterLeft ||
        .onBlockerUsed ||
        .onCharacterPlayed => const {TargetZone.character, TargetZone.field},
        _ => const {TargetZone.leader, TargetZone.character, TargetZone.field},
      };
      if (!watch.zones.expand(_partsOf).any(seen.contains)) {
        return 'watches a zone in which that never happens.';
      }
      if (trigger == .onCharacterLeft && watch.onlySelf) {
        return 'cannot react to its own card once that has left play.';
      }
      if (trigger == .onLifeLost && watch.toJson().length > 2) {
        return 'can only watch whose Life it is, because the cards are hidden.';
      }
    }
    if (mentionsTriggerCard(ability.toJson()) &&
        (!trigger.canWatch ||
            trigger == .onLifeLost ||
            ability.watch != null &&
                mentionsTriggerCard(ability.watch!.toJson()))) {
      return 'has no "triggerCard" with that trigger.';
    }
    if (ability.by.isNotEmpty && !trigger.canAskCause) {
      return 'cannot have "by" with that trigger.';
    }
    if (ability.by.contains(AbilityCause.opponentCharacter) &&
        !trigger.replaces &&
        trigger != .onRested &&
        trigger != .onCharacterPlayed) {
      return 'cannot ask for a Character of the opponent with that trigger.';
    }
    if (ability.toHand &&
        trigger != .onLifeLost &&
        trigger != .onCharacterLeft) {
      return 'cannot have "to" with that trigger.';
    }
    if (ability.from != null && trigger != .onCharacterPlayed) {
      return 'cannot have "from" with that trigger.';
    }
    if (ability.min < 1 || ability.min > 1 && !trigger.counts) {
      return 'cannot have that "min".';
    }
    bool counted(EffectStep e) => e is DrawCardsEffect && e.perTriggerCard;
    if (allSteps(ability.effects).any(counted) &&
        (!trigger.counts ||
            allSteps(ability.effects).where(counted).length !=
                ability.effects.where(counted).length)) {
      return 'has nothing that "perTriggerCard" could count.';
    }
    return null;
  }

  static String? _continuousProblem(CardType type, CardAbility ability) {
    if (ability.costs.isNotEmpty || ability.oncePerTurn || ability.optional) {
      return 'cannot have costs or limits.';
    }
    for (final effect in ability.effects) {
      if (effect is CardRuleEffect) {
        final leaders = effect is! AlsoNamedEffect;
        if (effect is! AnyNumberInDeckEffect && leaders && type != .leader) {
          return 'is a rule that only a Leader can have.';
        }
        if (ability.conditions.isNotEmpty || ability.energyRequired > 0) {
          return 'is a rule of the card, so it cannot have conditions.';
        }
        continue;
      }
      final reach = _reach(effect);
      if (reach == null || reach.$1 != .continuous) {
        return 'can only change power or cost, give keywords, or change '
            'rules of the card, without a duration.';
      }
      final target = reach.$2;
      if (target.onlySelf && target.owner == .opponent) {
        return 'cannot mean itself among the cards of the opponent.';
      }
      if (target.zone == .hand) {
        final isKept =
            effect is GrantKeywordEffect &&
            effect.keyword == .notPlayedByEffects;
        if (effect is! ModifyCostEffect &&
                effect is! ModifyCounterEffect &&
                !isKept ||
            target.orZone != null) {
          return 'can change nothing in hand but the cost and the Counter.';
        }
        if (target.onlySelf
            ? type == .leader || ability.energyRequired > 0
            : type == .event || target.owner != .self) {
          return "can only change itself, or the cards in its player's hand "
              'while it is in play.';
        }
        continue;
      }
      final reachable = switch (target.zone) {
        .leader => !target.onlySelf || type == .leader,
        .character => !target.onlySelf || type == .character,
        .leaderOrCharacter => !target.onlySelf || type != .stage,
        .field => true,
        .hand || .trash || .life || .deckTop => false,
      };
      if (!reachable || target.orZone != null || type == .event) {
        return 'cannot reach these cards.';
      }
    }
    return null;
  }

  /// Encodes this definition to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'colors': [for (final c in colors) c.name],
    if (cost != null) 'cost': cost,
    if (power != null) 'power': power,
    if (life != null) 'life': life,
    if (counter > 0) 'counter': counter,
    if (attributes.isNotEmpty)
      'attributes': [for (final a in attributes) a.name],
    if (traits.isNotEmpty) 'traits': traits,
    if (keywords.isNotEmpty) 'keywords': [for (final k in keywords) k.name],
    if (effectText.isNotEmpty) 'effectText': effectText,
    if (triggerText.isNotEmpty) 'triggerText': triggerText,
    if (abilities.isNotEmpty)
      'abilities': [for (final a in abilities) a.toJson()],
    if (imagePath != null) 'imagePath': imagePath,
    'setCode': setCode,
    'rarity': ?rarity?.name,
    if (isUnfinished) 'unfinished': true,
  };

  /// [toJson] with the [changes], for a screen on another device.
  Map<String, Object?> toWholeJson() => {
    ...toJson(),
    'changes': ?changes?._toJson(),
  };

  static String _inferSetCode(String id) {
    final dash = id.indexOf('-');
    return dash == -1 ? id : id.substring(0, dash);
  }
}

/// Tournament or casual deckbuilding format specifying legal packs and banlist
/// overrides.
@immutable
class GameFormat {
  /// Creates a [GameFormat].
  ///
  /// When [packIds] is empty, all packs loaded in the catalog are allowed.
  GameFormat({
    required String id,
    required String name,
    Set<String> packIds = const {},
    Set<String> bannedBaseIds = const {},
    Map<String, int> restrictedBaseIds = const {},
  }) : id = _validateNonEmpty(id, 'id', 'Format id must not be empty.'),
       name = _validateNonEmpty(name, 'name', 'Format name must not be empty.'),
       packIds = Set.unmodifiable({
         for (final packId in packIds)
           if (packId.trim().isNotEmpty) packId.trim(),
       }),
       bannedBaseIds = Set.unmodifiable({
         for (final baseId in bannedBaseIds) normalizeBaseCardId(baseId),
       }),
       restrictedBaseIds = Map.unmodifiable({
         for (final entry in restrictedBaseIds.entries)
           normalizeBaseCardId(entry.key): entry.value,
       }) {
    for (final entry in this.restrictedBaseIds.entries) {
      if (entry.value < 0) {
        throw ArgumentError.value(
          entry.value,
          'restrictedBaseIds[${entry.key}]',
          'Restriction limit must be >= 0.',
        );
      }
    }
  }

  /// Decodes a [GameFormat] from JSON.
  factory GameFormat.fromJson(Map<String, Object?> json) => GameFormat(
    id: _reqStr(json, 'id'),
    name: _reqStr(json, 'name'),
    packIds: _optStrList(json, 'packIds').toSet(),
    bannedBaseIds: _optStrList(json, 'bannedBaseIds').toSet(),
    restrictedBaseIds: _parseRestrictedBaseIds(
      json['restrictedBaseIds'],
      strict: true,
    ),
  );

  /// Stable format identifier (e.g. `standard`, `ex01-block`).
  final String id;

  /// Human-readable display name.
  final String name;

  /// Allowed pack IDs; empty means all packs in the active catalog are legal.
  final Set<String> packIds;

  /// Base card IDs banned in this format.
  final Set<String> bannedBaseIds;

  /// Base card IDs restricted to fewer than 4 copies in this format.
  final Map<String, int> restrictedBaseIds;

  /// Whether cards from [packId] are legal in this format.
  bool allowsPack(String packId) => packIds.isEmpty || packIds.contains(packId);

  /// Encodes this format to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (packIds.isNotEmpty) 'packIds': packIds.toList(),
    if (bannedBaseIds.isNotEmpty) 'bannedBaseIds': bannedBaseIds.toList(),
    if (restrictedBaseIds.isNotEmpty) 'restrictedBaseIds': restrictedBaseIds,
  };
}

/// A deck that comes with the cards: to play at once, to start a deck of one's
/// own from, and for the bot.
@immutable
class const StarterDeck({
  required final String id,
  required final DeckList deck,
}) {
  /// Decodes a [StarterDeck], and refuses what this version does not know.
  factory StarterDeck.fromJson(Object? json) {
    final fields = JsonFields(json, 'a starter deck');
    final id = fields.text('id');
    final starter = StarterDeck(
      id: id,
      deck: DeckList(
        name: fields.text('name'),
        leaderId: fields.text('leaderId').trim().toUpperCase(),
        mainDeck: [
          for (final item in fields.list('mainDeck'))
            _entry(JsonFields(item, 'a card of starter deck "$id"')),
        ],
      ),
    );
    fields.done();
    return starter;
  }

  static DeckEntry _entry(JsonFields fields) {
    final entry = DeckEntry(
      cardId: fields.text('cardId').trim().toUpperCase(),
      count: fields.number('count', min: 1),
    );
    fields.done();
    return entry;
  }

  /// Encodes this deck to JSON.
  Map<String, Object?> toJson() => {'id': id, ...deck.toJson()};
}

/// Runtime-loaded card database pack with optional banlist and image base URL.
@immutable
class CardPackManifest {
  /// Creates a [CardPackManifest].
  CardPackManifest({
    required this.packId,
    required this.name,
    required this.version,
    required List<CardDefinition> cards,
    this.revision,
    String? resourceLabel,
    this.imageBaseUrl,
    this.energyImagePath,
    Map<String, String> powers = const {},
    Set<String> bannedBaseIds = const {},
    Map<String, int> restrictedBaseIds = const {},
    List<GameFormat> formats = const [],
    this.voyage,
    this.rules,
    bool replacesBuiltIn = false,
    List<StarterDeck> starterDecks = const [],
    List<LearningPath> learning = const [],
    this.bot,
    this.results,
    this.prices,
  }) : replacesBuiltIn = replacesBuiltIn || rules != null,
       resourceLabel =
           resourceLabel ?? (rules?.words ?? const GameWords()).energy,
       starterDecks = List.unmodifiable(starterDecks),
       learning = List.unmodifiable(learning),
       powers = Map.unmodifiable(powers),
       cards = List.unmodifiable(cards),
       bannedBaseIds = Set.unmodifiable({
         for (final id in bannedBaseIds) normalizeBaseCardId(id),
       }),
       restrictedBaseIds = Map.unmodifiable({
         for (final entry in restrictedBaseIds.entries)
           normalizeBaseCardId(entry.key): entry.value,
       }),
       formats = List.unmodifiable(formats);

  /// Reads a manifest that somebody outside this repository wrote, and refuses
  /// fields that this version does not know, because the card would do
  /// something else than its author wrote.
  ///
  /// Throws a [FormatException] that says what is wrong with [jsonText], and
  /// with which cards.
  factory CardPackManifest.parse(String jsonText) {
    final trimmed = jsonText.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Card pack JSON must not be empty.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (error) {
      throw FormatException('Invalid JSON syntax: ${error.message}');
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Card pack JSON root must be a JSON object.');
    }

    final CardPackManifest manifest;
    try {
      manifest = readStrictly(
        decoded,
        'the pack',
        (json) => CardPackManifest._read(json, cards: _readCards(json)),
      );
      if (manifest.cards.isNotEmpty &&
          (manifest.learning.isNotEmpty || manifest.voyage != null)) {
        final catalog = CardCatalog.fromManifest(manifest);
        final problem =
            learningProblem(manifest.learning, catalog) ??
            manifest.voyage?.problemWith(catalog);
        if (problem != null) throw FormatException(problem);
      }
      // Fields and starter decks that do not fit are an ArgumentError.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (error) {
      final detail = error.message?.toString() ?? error.toString();
      throw FormatException('Invalid card pack manifest: $detail');
      // Malformed nested fields may throw TypeError during map decoding.
      // ignore: avoid_catching_errors
    } on TypeError catch (error) {
      throw FormatException('Invalid card pack field type: $error');
    } on FormatException catch (error) {
      throw FormatException('Invalid card pack manifest: ${error.message}');
    }
    if (manifest.cards.isEmpty) {
      throw const FormatException(
        'Card pack manifest must contain at least one card.',
      );
    }
    return manifest;
  }

  /// Decodes a [CardPackManifest] from JSON.
  factory CardPackManifest.fromJson(Map<String, Object?> json) =>
      CardPackManifest._read(
        json,
        cards: [
          for (final raw in _cardsIn(json))
            CardDefinition.fromJson(_castMap(raw)),
        ],
      );

  factory CardPackManifest._read(
    Map<String, Object?> json, {
    required List<CardDefinition> cards,
  }) {
    final rawBaseUrl = json['imageBaseUrl'] as String?;
    Uri? parsedBase;
    if (rawBaseUrl != null && rawBaseUrl.trim().isNotEmpty) {
      parsedBase = Uri.parse(rawBaseUrl.trim());
      final isLoopback =
          parsedBase.host == 'localhost' ||
          parsedBase.host == '127.0.0.1' ||
          parsedBase.host == '::1';
      final validScheme =
          parsedBase.scheme == 'https' ||
          (parsedBase.scheme == 'http' && isLoopback);
      if (!validScheme || parsedBase.host.isEmpty) {
        throw ArgumentError.value(
          rawBaseUrl,
          'imageBaseUrl',
          'imageBaseUrl must use https with a host (or http loopback for local dev).',
        );
      }
    }
    final rawResourceLabel = (json['resourceLabel'] as String?)?.trim();
    final rawFormats = json['formats'];
    if (rawFormats != null && rawFormats is! List) {
      throw ArgumentError.value(rawFormats, 'formats', 'Expected List.');
    }
    final fields = JsonFields(json, 'the pack');
    return CardPackManifest(
      packId: _reqStr(json, 'packId'),
      name: _reqStr(json, 'name'),
      version: _reqStr(json, 'version'),
      revision: fields['revision'] as String?,
      resourceLabel: (rawResourceLabel != null && rawResourceLabel.isNotEmpty)
          ? rawResourceLabel
          : null,
      imageBaseUrl: parsedBase,
      energyImagePath: fields['energyImagePath'] as String?,
      powers: {
        for (final MapEntry(:key, :value) in _castMap(
          fields['powers'] ?? const <String, Object?>{},
        ).entries)
          key: value! as String,
      },
      cards: cards,
      bannedBaseIds: _optStrList(json, 'bannedBaseIds').toSet(),
      restrictedBaseIds: _parseRestrictedBaseIds(json['restrictedBaseIds']),
      formats: [
        for (final raw in (rawFormats as List<Object?>?) ?? const [])
          GameFormat.fromJson(_castMap(raw)),
      ],
      voyage: json['voyage'] == null
          ? null
          : VoyageContent.fromJson(_castMap(json['voyage'])),
      learning: LearningPath.listFromJson(json),
      bot: fields.has('bot')
          ? PlanningWeights.fromJson(_castMap(fields['bot']))
          : null,
      results: fields.has('results')
          ? RealResults.fromJson(fields['results'])
          : null,
      prices: fields.has('prices')
          ? CardPrices.fromJson(fields['prices'])
          : null,
      rules: fields.has('rules') ? GameRules.fromJson(fields['rules']) : null,
      replacesBuiltIn: fields.flag('replacesBuiltIn'),
      starterDecks: [
        for (final raw in fields.list('starterDecks'))
          StarterDeck.fromJson(raw),
      ],
    );
  }

  static List<Object?> _cardsIn(Map<String, Object?> json) =>
      switch (json['cards']) {
        final List<Object?> cards => cards,
        final other => throw ArgumentError.value(
          other,
          'cards',
          'Expected cards List.',
        ),
      };

  /// The most problems that one error lists.
  static const _mostProblems = 20;

  /// Decodes all cards of [json], or throws an error with what is wrong with
  /// each of them.
  static List<CardDefinition> _readCards(Map<String, Object?> json) {
    final cards = <CardDefinition>[];
    final problems = <String>[];
    for (final (index, raw) in _cardsIn(json).indexed) {
      final where = switch (raw) {
        {'id': final String id} => 'card "$id"',
        _ => 'card number ${index + 1}',
      };
      try {
        cards.add(readStrictly(raw, where, CardDefinition.fromJson));
        // What does not fit is an ArgumentError.
        // ignore: avoid_catching_errors
      } on ArgumentError catch (error) {
        problems.add('${error.message}');
      }
    }
    if (problems.isEmpty) {
      return cards;
    }
    final more = problems.length - _mostProblems;
    throw FormatException(
      [
        if (problems.length > 1) '${problems.length} cards have a mistake.',
        ...problems.take(_mostProblems),
        if (more > 0) 'And $more more.',
      ].join('\n'),
    );
  }

  /// Stable identifier for this card pack.
  final String packId;

  /// Human-readable pack title.
  final String name;

  /// Semver or revision tag stored in match replays for compatibility.
  final String version;

  /// Where the files of this pack come from, such as a commit and its day. Only
  /// for people who look into a match, see `MatchVersions`.
  final String? revision;

  /// Display label for the game's attachable resource tokens (defaults to the
  /// word of the [rules]; operators or external packs may override this at
  /// runtime).
  final String resourceLabel;

  /// Optional runtime-configured base URL for resolving [CardDefinition.imagePath].
  final Uri? imageBaseUrl;

  /// Where the picture of one Energy is below [imageBaseUrl]. The app shows its
  /// middle, see [CardCatalog.energyImageUri].
  final String? energyImagePath;

  /// All card definitions included in this pack.
  final List<CardDefinition> cards;

  /// Base card IDs banned from constructed play.
  final Set<String> bannedBaseIds;

  /// What each card with this name fights with, such as `fire`, as the app calls
  /// it. It is only for the eyes and changes no rule.
  final Map<String, String> powers;

  /// Base card IDs restricted to fewer than 4 copies.
  final Map<String, int> restrictedBaseIds;

  /// Optional constructed formats declared by this pack.
  final List<GameFormat> formats;

  /// What this pack brings to voyages, the solo mode with a growing deck.
  final VoyageContent? voyage;

  /// Ways to learn the game with the cards of this pack. They take the place of
  /// the built-in ones.
  final List<LearningPath> learning;

  /// What the strongest bot should care about with these cards, or `null` for
  /// what it cares about anyway.
  final PlanningWeights? bot;

  /// How people did with the Leaders of this pack.
  final RealResults? results;

  /// What the cards of this pack cost on a market.
  final CardPrices? prices;

  /// How the game goes that these cards are for, or `null` for the built-in
  /// one.
  final GameRules? rules;

  /// Whether players get only these cards, without the built-in ones. Always so
  /// with [rules], for which the built-in cards are not made.
  final bool replacesBuiltIn;

  /// Decks to start with. They take the place of the built-in ones.
  final List<StarterDeck> starterDecks;

  /// Encodes this manifest to JSON.
  Map<String, Object?> toJson() => _toJson(isWhole: true);

  /// [toJson] as text. See [CardCatalog.jsonPieces].
  Iterable<String> get jsonPieces sync* {
    yield '{"cards":[';
    const most = 100;
    for (var from = 0; from < cards.length; from += most) {
      yield [for (final card in cards.skip(from).take(most)) jsonEncode(card)]
          .join(',');
      if (from + most < cards.length) yield ',';
    }
    yield ']';
    if (bot case final bot?) {
      yield ',"bot":';
      yield* bot.jsonPieces;
    }
    yield ',${jsonEncode(_toJson(isWhole: false)).substring(1)}';
  }

  /// Without the parts that take long, unless it [isWhole].
  Map<String, Object?> _toJson({required bool isWhole}) => {
    'packId': packId,
    'name': name,
    'version': version,
    'revision': ?revision,
    if (resourceLabel != (rules?.words ?? const GameWords()).energy)
      'resourceLabel': resourceLabel,
    if (imageBaseUrl != null) 'imageBaseUrl': imageBaseUrl.toString(),
    'energyImagePath': ?energyImagePath,
    if (powers.isNotEmpty) 'powers': powers,
    if (isWhole) 'cards': [for (final c in cards) c.toJson()],
    if (bannedBaseIds.isNotEmpty) 'bannedBaseIds': bannedBaseIds.toList(),
    if (restrictedBaseIds.isNotEmpty) 'restrictedBaseIds': restrictedBaseIds,
    if (formats.isNotEmpty) 'formats': [for (final f in formats) f.toJson()],
    if (voyage case final voyage?) 'voyage': voyage.toJson(),
    if (learning.isNotEmpty)
      'learning': [for (final path in learning) path.toJson()],
    if (isWhole) 'bot': ?bot?.toJson(),
    'results': ?results?.toJson(),
    'prices': ?prices?.toJson(),
    'rules': ?rules?.toJson(),
    if (replacesBuiltIn) 'replacesBuiltIn': true,
    if (starterDecks.isNotEmpty)
      'starterDecks': [for (final d in starterDecks) d.toJson()],
  };
}

/// Indexed, read-only lookup over one or more [CardPackManifest]s.
@immutable
class CardCatalog {
  /// Builds an indexed catalog from [manifest].
  ///
  /// Throws an [ArgumentError] if its starter decks do not fit.
  factory CardCatalog.fromManifest(
    CardPackManifest manifest, {
    GameRules? rules,
  }) {
    final byId = <String, CardDefinition>{};
    final packByCardId = <String, CardPackManifest>{};
    for (final card in manifest.cards) {
      byId[card.id] = card;
      packByCardId[card.id] = manifest;
    }
    return CardCatalog._(
      manifest: manifest,
      rules: rules ?? manifest.rules ?? GameRules.builtIn,
      packs: List.unmodifiable([manifest]),
      formats: _mergeFormats([manifest]),
      byId: Map.unmodifiable(byId),
      packByCardId: Map.unmodifiable(packByCardId),
    ).._checkStarterDecks();
  }

  /// Merges multiple [manifests] into one indexed catalog.
  ///
  /// Throws [ArgumentError] if [manifests] is empty or contains duplicate card
  /// IDs (within a pack or across packs), or if starter decks do not fit. The
  /// merged catalog takes its [resourceLabel] from the first pack unless it is
  /// given.
  factory CardCatalog.merge(
    List<CardPackManifest> manifests, {
    String? resourceLabel,
    GameRules? rules,
  }) {
    if (manifests.isEmpty) {
      throw ArgumentError.value(
        manifests,
        'manifests',
        'Must provide at least one pack manifest.',
      );
    }
    final byId = <String, CardDefinition>{};
    final packByCardId = <String, CardPackManifest>{};
    final allCards = <CardDefinition>[];
    final banned = <String>{};
    final restricted = <String, int>{};

    for (final pack in manifests) {
      for (final card in pack.cards) {
        final existing = packByCardId[card.id];
        if (existing != null) {
          throw ArgumentError.value(
            card.id,
            'manifests',
            'Duplicate card ID "${card.id}" in packs "${existing.packId}" '
                'and "${pack.packId}".',
          );
        }
        byId[card.id] = card;
        packByCardId[card.id] = pack;
        allCards.add(card);
      }
      banned.addAll(pack.bannedBaseIds);
      _mergeRestrictions(restricted, pack.restrictedBaseIds);
    }

    final formats = _mergeFormats(manifests);
    final mergedManifest = manifests.length == 1
        ? manifests.single
        : CardPackManifest(
            packId: manifests.map((m) => m.packId).join('+'),
            name: manifests.map((m) => m.name).join(' + '),
            version: manifests.map((m) => m.version).join('+'),
            revision: manifests.map((m) => m.revision).nonNulls.firstOrNull,
            resourceLabel: resourceLabel ?? manifests.first.resourceLabel,
            imageBaseUrl: manifests.first.imageBaseUrl,
            energyImagePath: manifests.first.energyImagePath,
            powers: {for (final pack in manifests) ...pack.powers},
            cards: allCards,
            bannedBaseIds: banned,
            restrictedBaseIds: restricted,
            formats: formats,
            learning: [for (final pack in manifests) ...pack.learning],
            bot: manifests.map((pack) => pack.bot).nonNulls.firstOrNull,
            results: manifests.map((pack) => pack.results).nonNulls.firstOrNull,
            prices: manifests.map((pack) => pack.prices).nonNulls.firstOrNull,
          );

    return CardCatalog._(
      manifest: mergedManifest,
      rules:
          rules ??
          manifests.map((pack) => pack.rules).nonNulls.firstOrNull ??
          GameRules.builtIn,
      packs: List.unmodifiable(manifests),
      formats: formats,
      byId: Map.unmodifiable(byId),
      packByCardId: Map.unmodifiable(packByCardId),
    ).._checkStarterDecks();
  }

  /// Decodes what [toJson] wrote.
  factory CardCatalog.fromJson(Map<String, Object?> json) => CardCatalog.merge(
    [
      for (final pack in json['packs']! as List<Object?>)
        CardPackManifest.fromJson(_castMap(pack)),
    ],
    resourceLabel: json['resourceLabel']! as String,
    rules: json.containsKey('rules') ? GameRules.fromJson(json['rules']) : null,
  );

  CardCatalog._({
    required this.manifest,
    required this.rules,
    required this.packs,
    required this.formats,
    required this.byId,
    required this._packByCardId,
  });

  /// Encodes the whole catalog, for another thread that plays with it.
  Map<String, Object?> toJson() => {
    'packs': [for (final pack in packs) pack.toJson()],
    'resourceLabel': manifest.resourceLabel,
    if (!identical(rules, GameRules.builtIn)) 'rules': rules.toJson(),
  };

  /// [toJson] as text, in pieces that each take only a moment. A page can do
  /// other things between them, which is why each is made when it is asked for.
  Iterable<String> get jsonPieces sync* {
    yield '{"packs":[';
    for (final (i, pack) in packs.indexed) {
      if (i > 0) yield ',';
      yield* pack.jsonPieces;
    }
    final rest = jsonEncode({
      'resourceLabel': manifest.resourceLabel,
      if (!identical(rules, GameRules.builtIn)) 'rules': rules.toJson(),
    });
    yield '],${rest.substring(1)}';
  }

  /// This catalog, in which [card] can be looked up too: a stand-in for one
  /// that a player cannot see.
  CardCatalog withHidden(CardDefinition card) => _with([card]);

  /// This catalog, in which those of [cards] can be looked up too that it does
  /// not have, such as the upgraded ones of somebody else's voyage.
  CardCatalog withMissing(Iterable<CardDefinition> cards) => _with([
    for (final card in cards)
      if (byId[card.id] == null) card,
  ]);

  CardCatalog _with(List<CardDefinition> cards) => CardCatalog._(
    manifest: manifest,
    rules: rules,
    packs: packs,
    formats: formats,
    byId: Map.unmodifiable({...byId, for (final card in cards) card.id: card}),
    packByCardId: _packByCardId,
  );

  /// Refuses packs whose players could not start, or not with those decks.
  void _checkStarterDecks() {
    final ids = <String>{};
    for (final pack in packs) {
      if (pack.replacesBuiltIn && pack.starterDecks.isEmpty) {
        throw ArgumentError.value(
          pack.packId,
          'starterDecks',
          'The pack hides the built-in cards, so it needs at least one deck in '
              '"starterDecks".',
        );
      }
      for (final StarterDeck(:id, :deck) in pack.starterDecks) {
        if (!ids.add(id)) {
          throw ArgumentError.value(
            id,
            'starterDecks',
            'There are two starter decks with the id "$id".',
          );
        }
        if (_needsOtherPack(pack, deck)) {
          continue;
        }
        final issues = validateDeck(deck, this);
        if (issues.isNotEmpty) {
          throw ArgumentError.value(
            id,
            'starterDecks',
            'Starter deck "$id" is not allowed: '
                '${issues.map((issue) => issue.message).join(' ')}',
          );
        }
      }
    }
  }

  /// Whether [deck] has cards that only come once [pack], which a player opened
  /// alone, joins others.
  bool _needsOtherPack(CardPackManifest pack, DeckList deck) =>
      packs.length == 1 && !pack.replacesBuiltIn && !hasCards(deck);

  /// Whether a deck with [leader] may hold [card].
  bool allowsInDeck(CardDefinition card, CardDefinition leader) =>
      allowsColors(card, leader) && leader.allowsInDeck(card);

  /// How many Energy cards a player with [leader] has.
  int energyOf(CardDefinition leader) =>
      leader.rules.whereType<EnergyDeckEffect>().firstOrNull?.size ??
      rules.maxEnergy;

  /// What an empty deck means for a player with [leader].
  EmptyDeck emptyDeckOf(CardDefinition leader) =>
      leader.rules.whereType<EmptyDeckEffect>().firstOrNull?.rule ??
      rules.emptyDeck;

  /// Where a face-up Life card of a player with [leader] goes when it would go
  /// to the hand.
  CardDestination handFromFaceUpLife(CardDefinition leader) =>
      leader.rules.whereType<FaceUpLifeEffect>().firstOrNull?.to ?? .hand;

  /// Whether any card asks if a hand was trashed in this turn.
  late final bool remembersTrashedHands = byId.values.any(
    (card) =>
        jsonEncode([for (final ability in card.abilities) ability.toJson()])
            .contains('"handTrashedThisTurn"'),
  );

  /// What cards here ask about the turn, so that a match remembers it.
  late final Set<TurnEvent> remembers = {
    for (final card in byId.values)
      for (final ability in card.abilities) ..._turnEventsIn(ability.toJson()),
  };

  static Iterable<TurnEvent> _turnEventsIn(Object? json) => switch (json) {
    {'kind': 'happenedThisTurn', 'what': final String what} => [
      TurnEvent.fromName(what),
    ],
    final Map<String, Object?> map => map.values.expand(_turnEventsIn),
    final List<Object?> list => list.expand(_turnEventsIn),
    _ => const [],
  };

  /// Whether a deck with [leader] may hold [card], as far as colors go.
  bool allowsColors(CardDefinition card, CardDefinition leader) =>
      !rules.leaderColors || card.colors.every(leader.colors.contains);

  /// The decks to start with: those of the packs, or else the built-in ones
  /// whose cards are there. Empty for a pack without any that a player opened
  /// alone.
  List<StarterDeck> get starterDecks => _starterDecks[this] ??= _findStarters();

  /// [starterDecks] by the ID that they have among the decks of a player. The
  /// server takes these IDs for a match, too, so that nobody has to build a deck
  /// first.
  ///
  /// The pack is in front, so that what a player changed about a built-in deck
  /// does not take the place of one of another game.
  Map<String, DeckList> get readyDecks {
    final prefix = packs.any((pack) => pack.starterDecks.isNotEmpty)
        ? 'starter-${manifest.packId}-'
        : 'starter-';
    return {
      for (final StarterDeck(:id, :deck) in starterDecks) '$prefix$id': deck,
    };
  }

  static final _starterDecks = Expando<List<StarterDeck>>();

  List<StarterDeck> _findStarters() {
    final own = [
      for (final pack in packs)
        for (final starter in pack.starterDecks)
          if (!_needsOtherPack(pack, starter.deck)) starter,
    ];
    return List.unmodifiable(
      own.isNotEmpty ? own : builtInStarterDecks.where((d) => hasCards(d.deck)),
    );
  }

  /// The starter deck that the bot plays when nobody has chosen one: if
  /// possible with another Leader than [against] or else other cards, and in the built-in game
  /// rather the blue one. `null` if none is legal.
  DeckList? opponentDeck({DeckList? against}) {
    final legal = [
      for (final StarterDeck(:id, :deck) in starterDecks)
        if (validateDeck(deck, this).isEmpty) (id: id, deck: deck),
    ];
    final blueFirst = [
      ...legal.where((d) => d.id == CardColor.blue.name),
      ...legal.where((d) => d.id != CardColor.blue.name),
    ].map((d) => d.deck);
    final cards = {...?against?.mainDeck};
    return blueFirst
            .where((deck) => deck.leaderId != against?.leaderId)
            .firstOrNull ??
        blueFirst
            .where(
              (deck) =>
                  deck.mainDeck.length != cards.length ||
                  !cards.containsAll(deck.mainDeck),
            )
            .firstOrNull ??
        blueFirst.firstOrNull;
  }

  /// Whether all cards of [deck] are in this catalog.
  bool hasCards(DeckList deck) =>
      this[deck.leaderId] != null &&
      deck.mainDeck.every((entry) => this[entry.cardId] != null);

  /// Differs between two catalogs if any card or the rules do, so that a client
  /// can tell whether it knows what the server plays with. The same in a
  /// browser and elsewhere.
  String get fingerprint {
    final ids = byId.keys.toList()..sort();
    return _fingerprintOf([
      for (final id in ids) jsonEncode(byId[id]!.toJson()),
      // Left out for the built-in ones, which clients from before did not count.
      if (!identical(rules, GameRules.builtIn)) jsonEncode(rules.toJson()),
    ]);
  }

  static String _fingerprintOf(Iterable<String> pieces) {
    const prime = 0x7FFFFFFF;
    var (a, b) = (1, 1);
    for (final piece in pieces) {
      for (final unit in piece.codeUnits) {
        a = (a * 31 + unit) % prime;
        b = (b * 257 + unit) % prime;
      }
    }
    return '${a.toRadixString(16)}-${b.toRadixString(16)}';
  }

  /// Differs between two bots, or `null` without one. Only the server works
  /// this out: numbers can look different in a browser.
  String? get botFingerprint => switch (manifest.bot) {
    final bot? => _fingerprintOf(bot.jsonPieces),
    null => null,
  };

  /// Underlying pack manifest (synthetic aggregate when built via
  /// [CardCatalog.merge]).
  final CardPackManifest manifest;

  /// How the game goes that these cards are for.
  final GameRules rules;

  /// What the game calls its parts on screen.
  GameWords get words => rules.words.withEnergy(manifest.resourceLabel);

  /// Source pack manifests contributing cards to this catalog.
  final List<CardPackManifest> packs;

  /// Constructed formats declared across [packs], merged by format ID.
  final List<GameFormat> formats;

  /// Cards indexed by uppercase printing ID.
  final Map<String, CardDefinition> byId;

  final Map<String, CardPackManifest> _packByCardId;

  /// Whether any card has a continuous ability. Matches without one skip the
  /// search for them.
  late final bool hasContinuousAbilities = byId.values.any(
    (card) => card.abilities.any((a) => a.trigger == .continuous),
  );

  /// The keywords that cards here have or can give to others.
  late final Set<CardKeyword> keywordsInUse = {
    for (final card in byId.values) ...[
      ...card.keywords,
      for (final ability in card.abilities)
        for (final step in CardDefinition.allSteps(ability.effects))
          if (step is GrantKeywordEffect) step.keyword,
    ],
  };

  /// Whether any card here can take the abilities of others away.
  late final bool canSilence = keywordsInUse.contains(CardKeyword.silenced);

  /// The costs that cards here have, from the lowest.
  List<int> get costs =>
      {for (final card in byId.values) ?card.cost}.toList()..sort();

  /// The triggers that abilities here have. A match looks for no others.
  late final Set<AbilityTrigger> triggersInUse = {
    for (final card in byId.values)
      for (final ability in card.abilities) ...[
        ability.trigger,
        ?ability.orTrigger,
        for (final step in CardDefinition.allSteps(ability.effects))
          if (step case GrantKeywordEffect(ability: final given?))
            given.trigger,
      ],
  };

  /// Looks up a card by exact printing ID (case-insensitive).
  CardDefinition? operator [](String cardId) =>
      byId[cardId] ?? byId[cardId.trim().toUpperCase()];

  /// Returns the source [CardPackManifest.packId] for [cardId], or `null` if
  /// unknown.
  String? packIdFor(String cardId) =>
      _packByCardId[cardId.trim().toUpperCase()]?.packId;

  /// Looks up a declared [GameFormat] by [id], or `null` if absent.
  GameFormat? formatById(String id) {
    final target = id.trim();
    for (final format in formats) {
      if (format.id == target) {
        return format;
      }
    }
    return null;
  }

  /// The definition of [card], as [require] finds it.
  CardDefinition of(CardInstance card) => card.definitionIn(this);

  /// Looks up a card and throws [StateError] if missing.
  CardDefinition require(String cardId) {
    final card = this[cardId];
    if (card == null) {
      throw StateError(
        'Card "$cardId" not found in catalog "${manifest.packId}".',
      );
    }
    return card;
  }

  /// Resolves the maximum legal copies for [baseCardId], optionally applying
  /// [format] banlist and restriction overrides (strictest limit wins).
  int maxCopiesFor(String baseCardId, {GameFormat? format}) {
    final normalized = normalizeBaseCardId(baseCardId);
    if (manifest.bannedBaseIds.contains(normalized) ||
        (format?.bannedBaseIds.contains(normalized) ?? false)) {
      return 0;
    }
    var limit =
        manifest.restrictedBaseIds[normalized] ??
        (this[normalized]?.isUnlimited ?? false
            ? rules.maxDeckSize
            : rules.copies);
    final formatLimit = format?.restrictedBaseIds[normalized];
    if (formatLimit != null && formatLimit < limit) {
      limit = formatLimit;
    }
    return limit;
  }

  /// Resolves a safe same-origin image URI under the source pack's
  /// [CardPackManifest.imageBaseUrl] for [card], or `null` if none configured
  /// or [CardDefinition.imagePath] is unsafe.
  Uri? imageUriFor(CardDefinition card) {
    final sourcePack =
        _packByCardId[card.id] ??
        _packByCardId[card.printedId] ??
        packs
            .where(
              (pack) =>
                  pack.voyage?.cards.any((own) => own.id == card.printedId) ??
                  false,
            )
            .firstOrNull;
    final base = sourcePack != null
        ? sourcePack.imageBaseUrl
        : manifest.imageBaseUrl;
    return _imageUri(base, card.imagePath);
  }

  /// The picture of one Energy, from the first pack that brings one, or `null`.
  /// It has to be as safe as one of [imageUriFor].
  Uri? get energyImageUri => packs
      .map((pack) => _imageUri(pack.imageBaseUrl, pack.energyImagePath))
      .nonNulls
      .firstOrNull;

  static Uri? _imageUri(Uri? base, String? imagePath) {
    final path = imagePath?.trim();
    if (base == null || path == null || path.isEmpty) {
      return null;
    }
    final lower = path.toLowerCase();
    if (path.contains('..') ||
        path.contains(':') ||
        path.contains(r'\') ||
        path.contains('?') ||
        path.contains('#') ||
        path.startsWith('//') ||
        lower.contains('%2e') ||
        lower.contains('%2f') ||
        lower.contains('%5c')) {
      return null;
    }
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    if (cleanPath.startsWith('/')) {
      return null;
    }
    final normalizedBase = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
    final resolved = normalizedBase.resolve(cleanPath);
    if (resolved.origin != normalizedBase.origin ||
        !resolved.path.startsWith(normalizedBase.path) ||
        resolved.hasQuery ||
        resolved.hasFragment) {
      return null;
    }
    return resolved;
  }

  /// Filters cards by optional search query, color, type, and cost.
  List<CardDefinition> search({
    String query = '',
    CardColor? color,
    CardType? type,
    int? cost,
  }) {
    final q = query.trim().toLowerCase();
    return [
      for (final card in manifest.cards)
        if ((color == null || card.colors.contains(color)) &&
            (type == null || card.type == type) &&
            (cost == null || card.cost == cost) &&
            (q.isEmpty ||
                card.name.toLowerCase().contains(q) ||
                card.id.toLowerCase().contains(q) ||
                card.traits.any((t) => t.toLowerCase().contains(q))))
          card,
    ];
  }

  static List<GameFormat> _mergeFormats(List<CardPackManifest> manifests) {
    final byId = <String, GameFormat>{};
    for (final pack in manifests) {
      for (final format in pack.formats) {
        final existing = byId[format.id];
        if (existing == null) {
          byId[format.id] = format;
          continue;
        }
        final mergedPackIds = existing.packIds.isEmpty || format.packIds.isEmpty
            ? const <String>{}
            : {...existing.packIds, ...format.packIds};
        final mergedRestricted = Map<String, int>.of(
          existing.restrictedBaseIds,
        );
        _mergeRestrictions(mergedRestricted, format.restrictedBaseIds);
        byId[format.id] = GameFormat(
          id: existing.id,
          name: existing.name,
          packIds: mergedPackIds,
          bannedBaseIds: {...existing.bannedBaseIds, ...format.bannedBaseIds},
          restrictedBaseIds: mergedRestricted,
        );
      }
    }
    return List.unmodifiable(byId.values);
  }

  static void _mergeRestrictions(
    Map<String, int> target,
    Map<String, int> source,
  ) {
    for (final entry in source.entries) {
      final current = target[entry.key];
      if (current == null || entry.value < current) {
        target[entry.key] = entry.value;
      }
    }
  }
}

String _reqStr(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.trim().isNotEmpty) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected non-empty String.');
}

List<String> _optStrList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return const [];
  }
  if (value is! List) {
    throw ArgumentError.value(value, key, 'Expected List.');
  }
  return [for (final item in value) item.toString()];
}

Map<String, Object?> _castMap(Object? value) {
  if (value is Map<String, Object?>) {
    return value;
  }
  if (value is Map) {
    return {for (final e in value.entries) e.key.toString(): e.value};
  }
  throw ArgumentError.value(value, 'item', 'Expected JSON object.');
}

String _validateNonEmpty(String value, String name, String message) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(value, name, message);
  }
  return trimmed;
}

Map<String, int> _parseRestrictedBaseIds(
  Object? rawRestricted, {
  bool strict = false,
}) {
  if (rawRestricted == null) {
    return const {};
  }
  if (rawRestricted is! Map) {
    if (strict) {
      throw ArgumentError.value(
        rawRestricted,
        'restrictedBaseIds',
        'Expected Map<String, int>.',
      );
    }
    return const {};
  }
  final restricted = <String, int>{};
  for (final entry in rawRestricted.entries) {
    final limit = entry.value;
    if (entry.key is String && limit is int && limit >= 0) {
      restricted[entry.key as String] = limit;
    } else if (strict) {
      throw ArgumentError.value(
        entry.value,
        'restrictedBaseIds[${entry.key}]',
        'Expected String key and non-negative int limit.',
      );
    }
  }
  return restricted;
}
