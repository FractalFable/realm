import 'dart:convert';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// Immutable UI state emitted by `CatalogCubit`.
@immutable
sealed class CatalogState {
  /// Creates a [CatalogState].
  const CatalogState();
}

/// The card catalog is currently loading.
final class CatalogLoading extends CatalogState {
  /// Creates a [CatalogLoading] state.
  const CatalogLoading();
}

/// The card catalog is loaded and ready for browsing and filtering.
final class CatalogReady extends CatalogState {
  /// Creates a [CatalogReady] state.
  CatalogReady({
    required this.catalog,
    required List<CardDefinition> filteredCards,
    this.query = '',
    this.selectedColor,
    this.selectedType,
    this.selectedCost,
    this.selectedPackId,
    this.selectedKeyword,
    this.selectedAttribute,
    this.selectedTrait,
    this.importError,
    this.homeCatalog,
  }) : filteredCards = List.unmodifiable(filteredCards);

  static final Map<String, String> _builtInPackJson = {
    starterPackId: jsonEncode(buildStarterPackManifest().toJson()),
    ex02PackId: jsonEncode(buildEx02PackManifest().toJson()),
  };

  /// Active card catalog.
  final CardCatalog catalog;

  /// The catalog that the app starts with and resets to. It can have cards that
  /// the server adds to the built-in ones.
  final CardCatalog? homeCatalog;

  /// Active free-text search query.
  final String query;

  /// Optional active color filter.
  final CardColor? selectedColor;

  /// Optional active card type filter.
  final CardType? selectedType;

  /// Optional active energy cost filter.
  final int? selectedCost;

  /// Optional active source pack ID filter.
  final String? selectedPackId;

  /// Optional active printed keyword filter.
  final CardKeyword? selectedKeyword;

  /// Optional active card attribute filter.
  final CardAttribute? selectedAttribute;

  /// Optional active card trait filter.
  final String? selectedTrait;

  /// Unmodifiable list of cards matching the active filters.
  final List<CardDefinition> filteredCards;

  /// Error message from the most recent failed pack import, if any.
  final String? importError;

  /// Whether any search query or facet filter is currently applied.
  bool get hasActiveFilters =>
      query.trim().isNotEmpty ||
      selectedColor != null ||
      selectedType != null ||
      selectedCost != null ||
      selectedPackId != null ||
      selectedKeyword != null ||
      selectedAttribute != null ||
      selectedTrait != null;

  /// Whether the active catalog is the single built-in starter pack.
  @visibleForTesting
  bool get isStarterPack => catalog.manifest.packId == starterPackId;

  /// Whether [catalog] is one that the player imported.
  bool get isImported => !identical(catalog, homeCatalog) && !isBuiltInCatalog;

  /// Whether every pack in [catalog] matches an unmodified built-in Corsair
  /// pack (`EX01` starter, `EX02` Tidebreak, or their merged default catalog).
  late final bool isBuiltInCatalog =
      catalog.packs.isNotEmpty &&
      catalog.packs.every((pack) {
        final expected = _builtInPackJson[pack.packId];
        return expected != null && jsonEncode(pack.toJson()) == expected;
      });

  /// Distinct source pack IDs present in [catalog], preserving pack order.
  late final List<String> availablePackIds = List.unmodifiable(
    {for (final pack in catalog.packs) pack.packId}.toList(),
  );

  /// Distinct keywords present on cards in [catalog], in enum declaration order.
  late final List<CardKeyword> availableKeywords = List.unmodifiable([
    for (final keyword in CardKeyword.values)
      if (catalog.manifest.cards.any((card) => card.keywords.contains(keyword)))
        keyword,
  ]);

  /// Distinct attributes of the cards in [catalog], in enum declaration order.
  late final List<CardAttribute> availableAttributes = List.unmodifiable(
    sortedAttributes({
      for (final card in catalog.manifest.cards) ...card.attributes,
    }),
  );

  /// Sorted distinct trimmed card traits available in [catalog] (deduplicated
  /// case-insensitively).
  late final List<String> availableTraits = List.unmodifiable(_collectTraits());

  List<String> _collectTraits() {
    final byLower = <String, String>{};
    final raw = <String>[
      for (final card in catalog.manifest.cards)
        for (final trait in card.traits)
          if (trait.trim().isNotEmpty) trait.trim(),
    ]..sort();
    for (final trait in raw) {
      byLower.putIfAbsent(trait.toLowerCase(), () => trait);
    }
    return byLower.values.toList();
  }

  /// Sorted distinct non-null card costs available in [catalog].
  late final List<int> availableCosts = List.unmodifiable(
    {for (final card in catalog.manifest.cards) ?card.cost}.toList()..sort(),
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! CatalogReady) {
      return false;
    }
    if (other.catalog != catalog ||
        other.query != query ||
        other.selectedColor != selectedColor ||
        other.selectedType != selectedType ||
        other.selectedCost != selectedCost ||
        other.selectedPackId != selectedPackId ||
        other.selectedKeyword != selectedKeyword ||
        other.selectedAttribute != selectedAttribute ||
        other.selectedTrait != selectedTrait ||
        other.importError != importError ||
        other.filteredCards.length != filteredCards.length) {
      return false;
    }
    for (var i = 0; i < filteredCards.length; i++) {
      if (other.filteredCards[i] != filteredCards[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    catalog,
    query,
    selectedColor,
    selectedType,
    selectedCost,
    selectedPackId,
    selectedKeyword,
    selectedAttribute,
    selectedTrait,
    importError,
    Object.hashAll(filteredCards),
  );
}
