part of '../card_catalog.dart';

/// The day from which older cards are no longer allowed in a [GameFormat].
@immutable
class FormatRotation {
  /// Creates a [FormatRotation] that begins at midnight UTC of [from].
  FormatRotation({required DateTime from, required Set<String> baseIds})
    : from = DateTime.utc(from.year, from.month, from.day),
      baseIds = Set.unmodifiable({
        for (final baseId in baseIds) normalizeBaseCardId(baseId),
      });

  /// Decodes a [FormatRotation] from JSON.
  factory FormatRotation.fromJson(Map<String, Object?> json) {
    final from = _reqStr(json, 'from');
    final day = DateTime.tryParse('${from}T00:00:00Z');
    // Days such as the 31st of April would become another one.
    if (day == null || _dayOf(day) != from) {
      throw ArgumentError.value(from, 'from', 'Expected a day: 2027-04-01.');
    }
    return FormatRotation(
      from: day,
      baseIds: _optStrList(json, 'baseIds').toSet(),
    );
  }

  static String _dayOf(DateTime day) => day.toIso8601String().substring(0, 10);

  /// When it begins. The same moment everywhere, so that an app and its server
  /// agree.
  final DateTime from;

  /// All cards that are out from then on, until the next rotation.
  final Set<String> baseIds;

  /// Encodes this rotation to JSON.
  Map<String, Object?> toJson() => {
    'from': _dayOf(from),
    'baseIds': baseIds.toList(),
  };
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
    Set<String> rotatedBaseIds = const {},
    List<(String, String)> bannedPairs = const [],
    List<FormatRotation> rotations = const [],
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
       }),
       rotatedBaseIds = Set.unmodifiable({
         for (final baseId in rotatedBaseIds) normalizeBaseCardId(baseId),
       }),
       bannedPairs = List.unmodifiable(
         // A pair that another pack has the other way round is the same.
         {
           for (final (a, b) in bannedPairs)
             ({
               normalizeBaseCardId(a),
               normalizeBaseCardId(b),
             }.toList()..sort()).join(' '): (
               normalizeBaseCardId(a),
               normalizeBaseCardId(b),
             ),
         }.values,
       ),
       rotations = List.unmodifiable(
         rotations.toList()..sort((a, b) => a.from.compareTo(b.from)),
       ) {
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
    rotatedBaseIds: _optStrList(json, 'rotatedBaseIds').toSet(),
    bannedPairs: [
      for (final pair in _optList(json, 'bannedPairs'))
        if (pair case [final String a, final String b])
          (a, b)
        else
          throw ArgumentError.value(
            pair,
            'bannedPairs',
            'Expected two card IDs.',
          ),
    ],
    rotations: [
      for (final rotation in _optList(json, 'rotations'))
        FormatRotation.fromJson(_castMap(rotation)),
    ],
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

  /// Base card IDs that were allowed once and are too old now.
  final Set<String> rotatedBaseIds;

  /// Base IDs of two cards each that may not be in one deck, its Leader
  /// included.
  final List<(String, String)> bannedPairs;

  /// What changes on which day, the earliest first. They count only through
  /// [on].
  final List<FormatRotation> rotations;

  late final List<GameFormat> _stages = [
    for (final rotation in rotations)
      GameFormat(
        id: id,
        name: name,
        packIds: packIds,
        bannedBaseIds: bannedBaseIds,
        restrictedBaseIds: restrictedBaseIds,
        rotatedBaseIds: {...rotatedBaseIds, ...rotation.baseIds},
        bannedPairs: bannedPairs,
      ),
  ];

  /// This format as it is at [now], without [rotations].
  GameFormat on(DateTime now) {
    final begun = rotations.lastIndexWhere((r) => !r.from.isAfter(now));
    return begun < 0 ? this : _stages[begun];
  }

  /// Those of [others] that may not be in one deck with [baseId].
  Iterable<String> foesOf(String baseId, Iterable<String> others) {
    final foes = {
      for (final (a, b) in bannedPairs)
        if (a == baseId) b else if (b == baseId) a,
    };
    return foes.isEmpty ? const [] : others.where(foes.contains);
  }

  /// Whether cards from [packId] are legal in this format.
  bool allowsPack(String packId) => packIds.isEmpty || packIds.contains(packId);

  /// Encodes this format to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (packIds.isNotEmpty) 'packIds': packIds.toList(),
    if (bannedBaseIds.isNotEmpty) 'bannedBaseIds': bannedBaseIds.toList(),
    if (restrictedBaseIds.isNotEmpty) 'restrictedBaseIds': restrictedBaseIds,
    if (rotatedBaseIds.isNotEmpty) 'rotatedBaseIds': rotatedBaseIds.toList(),
    if (bannedPairs.isNotEmpty)
      'bannedPairs': [
        for (final (a, b) in bannedPairs) [a, b],
      ],
    if (rotations.isNotEmpty)
      'rotations': [for (final rotation in rotations) rotation.toJson()],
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
