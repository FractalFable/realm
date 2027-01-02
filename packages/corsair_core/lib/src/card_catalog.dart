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

part 'card_catalog/ability_checks.dart';
part 'card_catalog/card_kinds.dart';
part 'card_catalog/card_pack.dart';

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
    _AbilityChecks.check(cleanId, type, abilities);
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
      if (e is SearchTopDeckEffect) ...allSteps(e.ifNone),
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
    required this._formats,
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
    formats: _formats,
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

  /// Constructed formats declared across [packs], merged by format ID. Nobody
  /// gets them without saying when, or a rotation would be missed.
  final List<GameFormat> _formats;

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

  /// The formats as they are at [now].
  List<GameFormat> formatsOn(DateTime now) => [
    for (final format in _formats) format.on(now),
  ];

  /// Looks up a declared [GameFormat] by [id] as it is at [now], or `null` if
  /// absent.
  GameFormat? formatById(String id, {required DateTime now}) {
    final target = id.trim();
    for (final format in _formats) {
      if (format.id == target) {
        return format.on(now);
      }
    }
    return null;
  }

  /// The format in which people play against each other unless they choose
  /// another one, as it is at [now]: the one with the ID `standard`.
  ///
  /// `null` if there is none or if it leaves out a whole pack, such as one of a
  /// player that knows nothing of formats. Then every deck is allowed.
  GameFormat? defaultFormat(DateTime now) {
    final format = formatById('standard', now: now);
    return format != null &&
            packs.every((pack) => format.allowsPack(pack.packId))
        ? format
        : null;
  }

  /// Whether [baseId] may be in no deck of [format] only because it is too old.
  bool isTooOld(String baseId, GameFormat? format) =>
      format != null &&
      format.rotatedBaseIds.contains(baseId) &&
      !format.bannedBaseIds.contains(baseId) &&
      !manifest.bannedBaseIds.contains(baseId);

  /// Why [card], of which [maxCopiesFor] allows none, may be in no deck of
  /// [format].
  String whyForbidden(CardDefinition card, GameFormat? format) =>
      isTooOld(card.baseCardId, format)
      ? '${card.nameWithId} is too old for ${format!.name}: its block has '
            'rotated out.'
      : format == null
      ? '${card.nameWithId} is forbidden.'
      : '${card.nameWithId} is forbidden in ${format.name}.';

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
        (format?.bannedBaseIds.contains(normalized) ?? false) ||
        (format?.rotatedBaseIds.contains(normalized) ?? false)) {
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
          rotatedBaseIds: {
            ...existing.rotatedBaseIds,
            ...format.rotatedBaseIds,
          },
          bannedPairs: [...existing.bannedPairs, ...format.bannedPairs],
          rotations: [
            for (final from in {
              for (final rotation in [
                ...existing.rotations,
                ...format.rotations,
              ])
                rotation.from,
            })
              FormatRotation(
                from: from,
                baseIds: {
                  ...existing.on(from).rotatedBaseIds,
                  ...format.on(from).rotatedBaseIds,
                },
              ),
          ],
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

List<Object?> _optList(Map<String, Object?> json, String key) =>
    switch (json[key]) {
      null => const [],
      final List<Object?> list => list,
      final other => throw ArgumentError.value(other, key, 'Expected List.'),
    };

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
