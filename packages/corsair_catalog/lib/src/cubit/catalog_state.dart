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
    this.importError,
  }) : filteredCards = List.unmodifiable(filteredCards);

  /// Active card catalog.
  final CardCatalog catalog;

  /// Active free-text search query.
  final String query;

  /// Optional active color filter.
  final CardColor? selectedColor;

  /// Optional active card type filter.
  final CardType? selectedType;

  /// Optional active energy cost filter.
  final int? selectedCost;

  /// Unmodifiable list of cards matching the active filters.
  final List<CardDefinition> filteredCards;

  /// Error message from the most recent failed pack import, if any.
  final String? importError;

  /// Whether any search query or facet filter is currently applied.
  bool get hasActiveFilters =>
      query.trim().isNotEmpty ||
      selectedColor != null ||
      selectedType != null ||
      selectedCost != null;

  /// Whether the active catalog is the built-in starter pack.
  bool get isStarterPack => catalog.manifest.packId == starterPackId;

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
    importError,
    Object.hashAll(filteredCards),
  );
}
