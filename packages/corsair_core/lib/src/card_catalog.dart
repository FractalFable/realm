import 'package:meta/meta.dart';

import 'ability.dart';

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

/// Core keyword abilities recognized natively by the combat engine.
enum CardKeyword {
  rush,
  blocker,
  doubleAttack,
  banish;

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
    );
  }

  const CardDefinition._({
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
  });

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
    );
  }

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

  /// Whether this card has non-empty rules text but no automated ability script.
  bool get isUnscripted =>
      effectText.trim().isNotEmpty && abilities.isEmpty && keywords.isEmpty;

  /// Returns whether this card has [keyword].
  bool hasKeyword(CardKeyword keyword) => keywords.contains(keyword);

  /// Returns all abilities on this card matching [trigger].
  List<CardAbility> abilitiesFor(AbilityTrigger trigger) => [
    for (final ability in abilities)
      if (ability.trigger == trigger) ability,
  ];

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
  };

  static String _inferSetCode(String id) {
    final dash = id.indexOf('-');
    return dash == -1 ? id : id.substring(0, dash);
  }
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
    this.resourceLabel = 'Energy',
    this.imageBaseUrl,
    Set<String> bannedBaseIds = const {},
    Map<String, int> restrictedBaseIds = const {},
  }) : cards = List.unmodifiable(cards),
       bannedBaseIds = Set.unmodifiable({
         for (final id in bannedBaseIds) normalizeBaseCardId(id),
       }),
       restrictedBaseIds = Map.unmodifiable({
         for (final entry in restrictedBaseIds.entries)
           normalizeBaseCardId(entry.key): entry.value,
       });

  /// Decodes a [CardPackManifest] from JSON.
  factory CardPackManifest.fromJson(Map<String, Object?> json) {
    final rawCards = json['cards'];
    if (rawCards is! List<Object?>) {
      throw ArgumentError.value(rawCards, 'cards', 'Expected cards List.');
    }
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
    final rawRestricted = json['restrictedBaseIds'];
    final restricted = <String, int>{};
    if (rawRestricted is Map) {
      for (final entry in rawRestricted.entries) {
        final limit = entry.value;
        if (entry.key is String && limit is int && limit >= 0) {
          restricted[entry.key as String] = limit;
        }
      }
    }
    final rawResourceLabel = (json['resourceLabel'] as String?)?.trim();
    return CardPackManifest(
      packId: _reqStr(json, 'packId'),
      name: _reqStr(json, 'name'),
      version: _reqStr(json, 'version'),
      resourceLabel: (rawResourceLabel != null && rawResourceLabel.isNotEmpty)
          ? rawResourceLabel
          : 'Energy',
      imageBaseUrl: parsedBase,
      cards: [
        for (final raw in rawCards) CardDefinition.fromJson(_castMap(raw)),
      ],
      bannedBaseIds: _optStrList(json, 'bannedBaseIds').toSet(),
      restrictedBaseIds: restricted,
    );
  }

  /// Stable identifier for this card pack.
  final String packId;

  /// Human-readable pack title.
  final String name;

  /// Semver or revision tag stored in match replays for compatibility.
  final String version;

  /// Display label for the game's attachable resource tokens (defaults to
  /// `'Energy'`; operators or external packs may override this at runtime).
  final String resourceLabel;

  /// Optional runtime-configured base URL for resolving [CardDefinition.imagePath].
  final Uri? imageBaseUrl;

  /// All card definitions included in this pack.
  final List<CardDefinition> cards;

  /// Base card IDs banned from constructed play.
  final Set<String> bannedBaseIds;

  /// Base card IDs restricted to fewer than 4 copies.
  final Map<String, int> restrictedBaseIds;

  /// Encodes this manifest to JSON.
  Map<String, Object?> toJson() => {
    'packId': packId,
    'name': name,
    'version': version,
    if (resourceLabel != 'Energy') 'resourceLabel': resourceLabel,
    if (imageBaseUrl != null) 'imageBaseUrl': imageBaseUrl.toString(),
    'cards': [for (final c in cards) c.toJson()],
    if (bannedBaseIds.isNotEmpty) 'bannedBaseIds': bannedBaseIds.toList(),
    if (restrictedBaseIds.isNotEmpty) 'restrictedBaseIds': restrictedBaseIds,
  };
}

/// Indexed, read-only lookup over a [CardPackManifest].
@immutable
class CardCatalog {
  /// Builds an indexed catalog from [manifest].
  factory CardCatalog.fromManifest(CardPackManifest manifest) {
    final byId = <String, CardDefinition>{};
    for (final card in manifest.cards) {
      byId[card.id] = card;
    }
    return CardCatalog._(manifest: manifest, byId: Map.unmodifiable(byId));
  }

  const CardCatalog._({required this.manifest, required this.byId});

  /// Underlying pack manifest.
  final CardPackManifest manifest;

  /// Cards indexed by uppercase printing ID.
  final Map<String, CardDefinition> byId;

  /// Looks up a card by exact printing ID (case-insensitive).
  CardDefinition? operator [](String cardId) =>
      byId[cardId.trim().toUpperCase()];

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

  /// Resolves the maximum legal copies for [baseCardId].
  int maxCopiesFor(String baseCardId) {
    final normalized = normalizeBaseCardId(baseCardId);
    if (manifest.bannedBaseIds.contains(normalized)) {
      return 0;
    }
    return manifest.restrictedBaseIds[normalized] ?? 4;
  }

  /// Resolves a safe same-origin image URI under [CardPackManifest.imageBaseUrl]
  /// for [card], or `null` if none configured or [CardDefinition.imagePath] is
  /// unsafe.
  Uri? imageUriFor(CardDefinition card) {
    final base = manifest.imageBaseUrl;
    final path = card.imagePath?.trim();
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
