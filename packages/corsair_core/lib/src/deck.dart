import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'game_rules.dart';

/// Single quantity + card ID row in a [DeckList].
@immutable
class const DeckEntry({
  required final String cardId,
  required final int count,

  /// After how many matches the newest copy came into the deck, in a mode where
  /// decks grow. `null` if all were there from the start, and in other decks.
  final int? joined,
}) {
  /// Decodes a [DeckEntry] from JSON.
  factory DeckEntry.fromJson(Map<String, Object?> json) => DeckEntry(
    cardId: (json['cardId']! as String).trim().toUpperCase(),
    count: json['count']! as int,
    joined: json['joined'] as int?,
  );

  /// Encodes this entry to JSON.
  Map<String, Object?> toJson() => {
    'cardId': cardId,
    'count': count,
    'joined': ?joined,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeckEntry &&
          other.cardId == cardId &&
          other.count == count &&
          other.joined == joined);

  @override
  int get hashCode => Object.hash(cardId, count, joined);
}

/// Constructed deck consisting of 1 Leader and a list of main-deck entries.
@immutable
class DeckList {
  /// Creates an immutable [DeckList].
  DeckList({
    required this.name,
    required this.leaderId,
    required List<DeckEntry> mainDeck,
  }) : mainDeck = List.unmodifiable(mainDeck);

  /// Decodes a [DeckList] from JSON.
  factory DeckList.fromJson(Map<String, Object?> json) => DeckList(
    name: (json['name'] as String?) ?? 'Deck',
    leaderId: (json['leaderId']! as String).trim().toUpperCase(),
    mainDeck: [
      for (final raw in json['mainDeck']! as List<Object?>)
        DeckEntry.fromJson((raw! as Map).cast<String, Object?>()),
    ],
  );

  /// Display name of the deck.
  final String name;

  /// Card ID of the deck's Leader.
  final String leaderId;

  /// The [name] with the number of the Leader, unless the player has already put
  /// that into it.
  String get nameWithLeader =>
      name.toUpperCase().contains('($leaderId)') ? name : '$name ($leaderId)';

  /// Main deck card entries (Characters, Events, Stages).
  final List<DeckEntry> mainDeck;

  /// Total card count in the main deck.
  int get mainDeckCount =>
      mainDeck.fold<int>(0, (sum, entry) => sum + entry.count);

  /// Expands [mainDeck] into a flat 50-element list of printing IDs.
  List<String> expandMainDeck() => [
    for (final entry in mainDeck)
      for (var i = 0; i < entry.count; i++) entry.cardId,
  ];

  /// Encodes this deck to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'leaderId': leaderId,
    'mainDeck': [for (final e in mainDeck) e.toJson()],
  };
}

/// Category of deck validation or parse failure.
enum DeckIssueCode {
  syntaxError,
  missingLeader,
  multipleLeaders,
  invalidLeaderType,
  unknownCard,
  wrongMainDeckSize,
  leaderInMainDeck,
  colorMismatch,
  notAllowedByLeader,
  copyLimitExceeded,
  bannedCard,
  nonPositiveCount,
  cardNotInFormat,
  restrictedExceeded,

  /// The card was allowed in the format once, and is too old now.
  rotatedCard,

  /// Two cards that the format does not allow together.
  bannedPair,
}

/// Structured deck parsing or legality issue.
@immutable
class const DeckValidationIssue({
  required final DeckIssueCode code,
  required final String message,
  final String? cardId,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeckValidationIssue &&
          other.code == code &&
          other.message == message &&
          other.cardId == cardId);

  @override
  int get hashCode => Object.hash(code, message, cardId);

  @override
  String toString() => 'DeckValidationIssue($code, $cardId: $message)';
}

/// Outcome of parsing an standard text decklist (`4xSET01-001`).
@immutable
class DeckParseResult {
  /// Creates a [DeckParseResult].
  DeckParseResult({this.deck, List<DeckValidationIssue> issues = const []})
    : issues = List.unmodifiable(issues);

  /// Parsed deck, or `null` if no Leader could be identified.
  final DeckList? deck;

  /// Parse and legality issues discovered during import.
  final List<DeckValidationIssue> issues;

  /// Whether the deck parsed cleanly and is tournament-legal.
  bool get isValid => deck != null && issues.isEmpty;
}

final _deckLinePattern = RegExp(r'^(\d+)\s*[xX]\s*([A-Za-z0-9_-]+)$');

/// Parses standard standard text decklist text (`1xSET01-001`, `4xEX01-012`) and
/// validates it against [catalog].
DeckParseResult parseDeckListText(
  String text, {
  required CardCatalog catalog,
  String name = 'Imported Deck',
}) {
  final words = catalog.words;
  final parseIssues = <DeckValidationIssue>[];
  final counts = <String, int>{};
  String? leaderId;

  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('//') || line.startsWith('#')) {
      continue;
    }
    final match = _deckLinePattern.firstMatch(line);
    if (match == null) {
      parseIssues.add(
        DeckValidationIssue(
          code: .syntaxError,
          message: 'Invalid deck line "$line" (expected "<count>x<cardId>").',
        ),
      );
      continue;
    }
    final count = int.parse(match.group(1)!);
    final cardId = match.group(2)!.toUpperCase();
    if (count <= 0) {
      parseIssues.add(
        DeckValidationIssue(
          code: .nonPositiveCount,
          cardId: cardId,
          message: 'Card count must be positive.',
        ),
      );
      continue;
    }
    final def = catalog[cardId];
    if (def == null) {
      parseIssues.add(
        DeckValidationIssue(
          code: .unknownCard,
          cardId: cardId,
          message: 'Unknown card "$cardId" in active catalog.',
        ),
      );
      continue;
    }
    if (def.type == .leader) {
      if (leaderId != null || count != 1) {
        parseIssues.add(
          DeckValidationIssue(
            code: .multipleLeaders,
            cardId: cardId,
            message: 'Deck must contain exactly 1 ${words.leader}.',
          ),
        );
      } else {
        leaderId = def.id;
      }
    } else {
      counts[def.id] = (counts[def.id] ?? 0) + count;
    }
  }

  if (leaderId == null) {
    parseIssues.add(
      DeckValidationIssue(
        code: .missingLeader,
        message: 'Deck is missing a ${words.leader} card.',
      ),
    );
    return DeckParseResult(issues: parseIssues);
  }

  final deck = DeckList(
    name: name,
    leaderId: leaderId,
    mainDeck: [
      for (final entry in counts.entries)
        DeckEntry(cardId: entry.key, count: entry.value),
    ],
  );
  final validationIssues = validateDeck(deck, catalog);
  return DeckParseResult(
    deck: deck,
    issues: [...parseIssues, ...validationIssues],
  );
}

/// Formats [deck] into canonical standard text text (`1xLEADER\n4xCARD...`).
String formatDeckListText(DeckList deck) {
  final buffer = StringBuffer('1x${deck.leaderId}\n');
  final sorted = List<DeckEntry>.of(deck.mainDeck)
    ..sort((a, b) => a.cardId.compareTo(b.cardId));
  for (final entry in sorted) {
    buffer.writeln('${entry.count}x${entry.cardId}');
  }
  return buffer.toString().trimRight();
}

/// Validates [deck] against official constructed rules, [catalog] banlist,
/// and an optional [format].
List<DeckValidationIssue> validateDeck(
  DeckList deck,
  CardCatalog catalog, {
  GameFormat? format,
}) {
  final words = catalog.words;
  final issues = <DeckValidationIssue>[];
  final leader = catalog[deck.leaderId];
  final cards = <String, CardDefinition>{};
  String nameOf(String baseId) =>
      (cards[baseId] ?? catalog[baseId])?.nameWithId ?? baseId;
  DeckValidationIssue forbidden(String cardId, String baseId) =>
      format != null &&
          format.rotatedBaseIds.contains(baseId) &&
          !format.bannedBaseIds.contains(baseId) &&
          !catalog.manifest.bannedBaseIds.contains(baseId)
      ? DeckValidationIssue(
          code: .rotatedCard,
          cardId: cardId,
          message:
              '${nameOf(baseId)} is too old for ${format.name}: its block has '
              'rotated out.',
        )
      : DeckValidationIssue(
          code: .bannedCard,
          cardId: cardId,
          message: format == null
              ? '${nameOf(baseId)} is forbidden.'
              : '${nameOf(baseId)} is forbidden in ${format.name}.',
        );
  if (leader == null) {
    issues.add(
      DeckValidationIssue(
        code: .unknownCard,
        cardId: deck.leaderId,
        message:
            '${words.leader} "${deck.leaderId}" does not exist in catalog.',
      ),
    );
  } else if (leader.type != .leader) {
    issues.add(
      DeckValidationIssue(
        code: .invalidLeaderType,
        cardId: deck.leaderId,
        message: '"${deck.leaderId}" is not a ${words.leader} card.',
      ),
    );
  } else {
    cards[leader.baseCardId] = leader;
    if (format != null && format.packIds.isNotEmpty) {
      final leaderPack = catalog.packIdFor(leader.id);
      if (leaderPack == null || !format.allowsPack(leaderPack)) {
        issues.add(
          DeckValidationIssue(
            code: .cardNotInFormat,
            cardId: leader.id,
            message: '${leader.nameWithId} is not allowed in ${format.name}.',
          ),
        );
      }
    }
    if (catalog.maxCopiesFor(leader.baseCardId, format: format) == 0) {
      issues.add(forbidden(leader.id, leader.baseCardId));
    }
  }

  var totalCards = 0;
  final copiesByBaseId = <String, int>{};
  for (final entry in deck.mainDeck) {
    if (entry.count <= 0) {
      issues.add(
        DeckValidationIssue(
          code: .nonPositiveCount,
          cardId: entry.cardId,
          message: 'Entry count for "${entry.cardId}" must be positive.',
        ),
      );
      continue;
    }
    totalCards += entry.count;
    final card = catalog[entry.cardId];
    if (card == null) {
      issues.add(
        DeckValidationIssue(
          code: .unknownCard,
          cardId: entry.cardId,
          message: 'Card "${entry.cardId}" does not exist in catalog.',
        ),
      );
      continue;
    }
    if (card.type == .leader) {
      issues.add(
        DeckValidationIssue(
          code: .leaderInMainDeck,
          cardId: card.id,
          message:
              '${words.leader} "${card.id}" cannot be placed in the main deck.',
        ),
      );
    }
    if (leader != null &&
        leader.type == .leader &&
        !catalog.allowsColors(card, leader)) {
      issues.add(
        DeckValidationIssue(
          code: .colorMismatch,
          cardId: card.id,
          message:
              '"${card.id}" color(s) do not match ${words.leader} "${leader.id}".',
        ),
      );
    }
    if (leader != null && !leader.allowsInDeck(card)) {
      issues.add(
        DeckValidationIssue(
          code: .notAllowedByLeader,
          cardId: card.id,
          message:
              '${words.leader} "${leader.id}" does not allow "${card.id}" in '
              'its deck.',
        ),
      );
    }
    if (format != null && format.packIds.isNotEmpty) {
      final cardPack = catalog.packIdFor(card.id);
      if (cardPack == null || !format.allowsPack(cardPack)) {
        issues.add(
          DeckValidationIssue(
            code: .cardNotInFormat,
            cardId: card.id,
            message: '${card.nameWithId} is not allowed in ${format.name}.',
          ),
        );
      }
    }
    cards[card.baseCardId] ??= card;
    copiesByBaseId[card.baseCardId] =
        (copiesByBaseId[card.baseCardId] ?? 0) + entry.count;
  }

  for (final MapEntry(key: baseId, value: copies) in copiesByBaseId.entries) {
    final maxAllowed = catalog.maxCopiesFor(baseId, format: format);
    if (maxAllowed == 0) {
      issues.add(forbidden(baseId, baseId));
    } else if (copies > maxAllowed) {
      final formatLimit = format?.restrictedBaseIds[baseId];
      if (formatLimit != null && formatLimit == maxAllowed) {
        issues.add(
          DeckValidationIssue(
            code: .restrictedExceeded,
            cardId: baseId,
            message:
                '${nameOf(baseId)} is limited to $formatLimit in '
                '${format!.name}, and the deck has $copies.',
          ),
        );
      } else {
        issues.add(
          DeckValidationIssue(
            code: .copyLimitExceeded,
            cardId: baseId,
            message:
                '${nameOf(baseId)} has $copies copies (max $maxAllowed '
                'allowed).',
          ),
        );
      }
    }
  }

  for (final (a, b) in format?.bannedPairs ?? const <(String, String)>[]) {
    if (cards.containsKey(a) && cards.containsKey(b)) {
      // The one that can leave the deck.
      final (stays, goes) = b == leader?.baseCardId ? (b, a) : (a, b);
      issues.add(
        DeckValidationIssue(
          code: .bannedPair,
          cardId: goes,
          message:
              '${nameOf(goes)} may not be in one deck with ${nameOf(stays)} '
              'in ${format!.name}.',
        ),
      );
    }
  }

  final GameRules(:minDeckSize, :maxDeckSize) = catalog.rules;
  if (totalCards < minDeckSize || totalCards > maxDeckSize) {
    final size = minDeckSize == maxDeckSize
        ? '$minDeckSize'
        : '$minDeckSize to $maxDeckSize';
    issues.add(
      DeckValidationIssue(
        code: .wrongMainDeckSize,
        message: 'Main deck has $totalCards cards (must be $size).',
      ),
    );
  } else if (leader?.life case final life?) {
    final dealt = catalog.rules.dealt(life);
    if (dealt >= totalCards) {
      issues.add(
        DeckValidationIssue(
          code: .wrongMainDeckSize,
          cardId: deck.leaderId,
          message:
              'Main deck has $totalCards cards, but a player with ${words.leader} '
              '"${deck.leaderId}" gets $dealt before the first turn.',
        ),
      );
    }
  }

  return issues;
}

/// What the two sides of a match are called where nobody is "you": by their
/// decks, with a number where those look the same.
(String, String) soloSideNames(DeckList first, DeckList second) {
  final (a, b) = (first.nameWithLeader, second.nameWithLeader);
  return a == b ? ('$a #1', '$b #2') : (a, b);
}
