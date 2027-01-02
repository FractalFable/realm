import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/foundation.dart';

/// Immutable UI state emitted by `DeckBuilderCubit`.
@immutable
sealed class DeckBuilderState {
  const DeckBuilderState();
}

/// Initial or refreshing load state while decks are being fetched.
@immutable
final class const DeckBuilderLoading() extends DeckBuilderState;

/// Unrecoverable load failure with a user-facing [message].
@immutable
final class const DeckBuilderFailure(final String message)
    extends DeckBuilderState {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeckBuilderFailure && other.message == message);

  @override
  int get hashCode => message.hashCode;

  @override
  String toString() => 'DeckBuilderFailure($message)';
}

/// Active editing state for the deck builder.
@immutable
final class DeckBuilderReady extends DeckBuilderState {
  /// Creates a ready deck builder state with unmodifiable collections.
  DeckBuilderReady({
    required List<SavedDeckDto> decks,
    required this.draftName,
    required this.leaderId,
    required List<DeckEntry> entries,
    required List<DeckValidationIssue> validationIssues,
    this.activeDeckId,
    this.opening = 0,
    this.searchQuery = '',
    this.typeFilter,
    this.packFilter,
    this.keywordFilter,
    this.attributeFilter,
    this.selectedFormatId,
    this.isSaving = false,
    this.statusMessage,
  }) : decks = List.unmodifiable(decks),
       entries = List.unmodifiable(entries),
       validationIssues = List.unmodifiable(validationIssues);

  /// Saved decks known to the repository.
  final List<SavedDeckDto> decks;

  /// Identifier of the currently selected saved deck, or `null` for an unsaved
  /// draft.
  final String? activeDeckId;

  /// Another number for each deck that is opened, also for an unsaved one, and
  /// the same while people change and save it.
  final int opening;

  /// Editable deck title.
  final String draftName;

  /// Printing ID of the active Leader card.
  final String leaderId;

  /// Main deck entries (Characters, Events, Stages).
  final List<DeckEntry> entries;

  /// Live legality and parse issues for the active draft.
  final List<DeckValidationIssue> validationIssues;

  /// Current case-insensitive search filter over the card pool.
  final String searchQuery;

  /// Optional non-leader card type filter over the card pool.
  final CardType? typeFilter;

  /// Optional source pack ID filter over the card pool.
  final String? packFilter;

  /// Optional printed keyword filter over the card pool.
  final CardKeyword? keywordFilter;

  /// Optional attribute filter over the card pool.
  final CardAttribute? attributeFilter;

  /// Selected [GameFormat.id] for legality checks, or `null` for all packs.
  final String? selectedFormatId;

  /// Whether a save or delete request is currently in flight.
  final bool isSaving;

  /// Optional one-shot feedback message (e.g. copy limit reached, saved).
  final String? statusMessage;

  /// Resolves the active [GameFormat] from [catalog], or `null` for all packs.
  GameFormat? selectedFormat(CardCatalog catalog) => selectedFormatId == null
      ? null
      : catalog.formatById(selectedFormatId!, now: DateTime.now());

  /// Total number of cards currently in [entries].
  int get totalMainDeckCards =>
      entries.fold<int>(0, (sum, entry) => sum + entry.count);

  /// Whether the active draft passes all constructed legality rules.
  bool get isLegal => validationIssues.isEmpty;

  /// Currently selected [SavedDeckDto], or `null` if editing an unsaved draft.
  SavedDeckDto? get activeSavedDeck {
    final id = activeDeckId;
    if (id == null) {
      return null;
    }
    for (final deck in decks) {
      if (deck.id == id) {
        return deck;
      }
    }
    return null;
  }

  /// Whether this differs from what is saved, in any order of its cards.
  bool get hasUnsavedChanges {
    final saved = activeSavedDeck;
    return saved == null ||
        saved.name != draftName ||
        !hasSameCards(saved.leaderId, saved.mainDeck);
  }

  /// Whether the deck has this leader and these cards, in any order.
  bool hasSameCards(String leaderId, List<DeckEntry> entries) {
    Map<String, int> counts(List<DeckEntry> entries) => {
      for (final entry in entries) entry.cardId: entry.count,
    };
    final own = counts(this.entries);
    final other = counts(entries);
    return this.leaderId == leaderId &&
        own.length == other.length &&
        own.entries.every((entry) => other[entry.key] == entry.value);
  }

  /// Returns the current copy count of exact printing [cardId] in [entries].
  int countOf(String cardId) {
    final normalized = cardId.trim().toUpperCase();
    for (final entry in entries) {
      if (entry.cardId == normalized) {
        return entry.count;
      }
    }
    return 0;
  }

  /// Returns the current total copy count across all printings sharing
  /// [baseCardId].
  int countOfBaseId(String baseCardId) {
    final normalized = normalizeBaseCardId(baseCardId);
    var total = 0;
    for (final entry in entries) {
      if (normalizeBaseCardId(entry.cardId) == normalized) {
        total += entry.count;
      }
    }
    return total;
  }

  /// Converts the current draft into a pure-Dart [DeckList].
  DeckList toDeckList() =>
      DeckList(name: draftName, leaderId: leaderId, mainDeck: entries);

  /// Returns distinct keywords present on non-leader cards in [catalog].
  List<CardKeyword> availableKeywords(CardCatalog catalog) => [
    for (final keyword in CardKeyword.values)
      if (catalog.manifest.cards.any(
        (card) => card.type != .leader && card.keywords.contains(keyword),
      ))
        keyword,
  ];

  /// Returns distinct attributes of the non-leader cards in [catalog].
  List<CardAttribute> availableAttributes(CardCatalog catalog) =>
      sortedAttributes({
        for (final card in catalog.manifest.cards)
          if (card.type != .leader) ...card.attributes,
      });

  /// Returns main-deck cards from [catalog] that the active Leader may
  /// have, filtered to [typeFilter], [packFilter], [keywordFilter],
  /// [attributeFilter], and [searchQuery], sorted by cost then ID.
  List<CardDefinition> filteredPool(CardCatalog catalog) {
    final leader = catalog[leaderId];
    final q = searchQuery.trim().toLowerCase();
    return [
      for (final card in catalog.manifest.cards)
        if (card.type != .leader &&
            (leader == null || catalog.allowsInDeck(card, leader)) &&
            (typeFilter == null || card.type == typeFilter) &&
            (packFilter == null || catalog.packIdFor(card.id) == packFilter) &&
            (keywordFilter == null || card.keywords.contains(keywordFilter)) &&
            (attributeFilter == null ||
                card.attributes.contains(attributeFilter)) &&
            (q.isEmpty ||
                card.name.toLowerCase().contains(q) ||
                card.id.toLowerCase().contains(q) ||
                card.effectText.toLowerCase().contains(q) ||
                card.traits.any((t) => t.toLowerCase().contains(q))))
          card,
    ]..sort((a, b) {
      final costCompare = (a.cost ?? 0).compareTo(b.cost ?? 0);
      return costCompare != 0 ? costCompare : a.id.compareTo(b.id);
    });
  }

  /// Computes a cost curve histogram (buckets `0` through `7`, where `7`
  /// aggregates cost 7 or higher) for [entries] against [catalog].
  Map<int, int> costCurve(CardCatalog catalog) {
    final buckets = {for (var cost = 0; cost <= 7; cost++) cost: 0};
    for (final entry in entries) {
      final card = catalog[entry.cardId];
      final rawCost = card?.cost ?? 0;
      final bucket = rawCost >= 7 ? 7 : (rawCost < 0 ? 0 : rawCost);
      buckets[bucket] = (buckets[bucket] ?? 0) + entry.count;
    }
    return buckets;
  }

  /// Returns a copy of this state with updated fields.
  DeckBuilderReady copyWith({
    List<SavedDeckDto>? decks,
    String? Function()? activeDeckId,
    int? opening,
    String? draftName,
    String? leaderId,
    List<DeckEntry>? entries,
    List<DeckValidationIssue>? validationIssues,
    String? searchQuery,
    CardType? Function()? typeFilter,
    String? Function()? packFilter,
    CardKeyword? Function()? keywordFilter,
    CardAttribute? Function()? attributeFilter,
    String? Function()? selectedFormatId,
    bool? isSaving,
    String? Function()? statusMessage,
  }) => DeckBuilderReady(
    decks: decks ?? this.decks,
    activeDeckId: activeDeckId != null ? activeDeckId() : this.activeDeckId,
    opening: opening ?? this.opening,
    draftName: draftName ?? this.draftName,
    leaderId: leaderId ?? this.leaderId,
    entries: entries ?? this.entries,
    validationIssues: validationIssues ?? this.validationIssues,
    searchQuery: searchQuery ?? this.searchQuery,
    typeFilter: typeFilter != null ? typeFilter() : this.typeFilter,
    packFilter: packFilter != null ? packFilter() : this.packFilter,
    keywordFilter: keywordFilter != null ? keywordFilter() : this.keywordFilter,
    attributeFilter: attributeFilter != null
        ? attributeFilter()
        : this.attributeFilter,
    selectedFormatId: selectedFormatId != null
        ? selectedFormatId()
        : this.selectedFormatId,
    isSaving: isSaving ?? this.isSaving,
    statusMessage: statusMessage != null ? statusMessage() : this.statusMessage,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeckBuilderReady &&
          other.activeDeckId == activeDeckId &&
          other.opening == opening &&
          other.draftName == draftName &&
          other.leaderId == leaderId &&
          other.searchQuery == searchQuery &&
          other.typeFilter == typeFilter &&
          other.packFilter == packFilter &&
          other.keywordFilter == keywordFilter &&
          other.attributeFilter == attributeFilter &&
          other.selectedFormatId == selectedFormatId &&
          other.isSaving == isSaving &&
          other.statusMessage == statusMessage &&
          _savedDeckListEquals(other.decks, decks) &&
          listEquals(other.entries, entries) &&
          listEquals(other.validationIssues, validationIssues));

  @override
  int get hashCode => Object.hash(
    activeDeckId,
    opening,
    draftName,
    leaderId,
    searchQuery,
    typeFilter,
    packFilter,
    keywordFilter,
    attributeFilter,
    selectedFormatId,
    isSaving,
    statusMessage,
    Object.hashAll(
      decks.map(
        (d) => Object.hash(
          d.id,
          d.name,
          d.leaderId,
          d.isValid,
          d.updatedAt,
          Object.hashAll(d.mainDeck),
        ),
      ),
    ),
    Object.hashAll(entries),
    Object.hashAll(validationIssues),
  );
}

bool _savedDeckListEquals(List<SavedDeckDto> a, List<SavedDeckDto> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    final left = a[i];
    final right = b[i];
    if (left.id != right.id ||
        left.name != right.name ||
        left.leaderId != right.leaderId ||
        left.isValid != right.isValid ||
        left.updatedAt != right.updatedAt ||
        !listEquals(left.mainDeck, right.mainDeck)) {
      return false;
    }
  }
  return true;
}
