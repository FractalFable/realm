import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../repositories/catalog_repository.dart';
import 'catalog_state.dart';

/// Manages the active [CardCatalog], search/filter facets, and runtime JSON
/// card pack imports.
class CatalogCubit extends Cubit<CatalogState> {
  /// Creates a [CatalogCubit] backed by a [CatalogRepository].
  ///
  /// Starts in [CatalogLoading]; call [load] to initialize the catalog.
  CatalogCubit(this._repository) : super(const CatalogLoading());

  final CatalogRepository _repository;
  late final CardCatalog _home = _repository.resetToStarterPack();
  int _latestRequest = 0;

  /// Loads the initial catalog from the repository.
  ///
  /// If called multiple times concurrently, only the latest load takes effect.
  Future<void> load() async {
    final requestId = ++_latestRequest;
    emit(const CatalogLoading());
    try {
      final catalog = await _repository.loadInitialCatalog();
      if (isClosed || requestId != _latestRequest) {
        return;
      }
      emit(_buildReady(catalog: catalog));
    } on Exception catch (error) {
      if (isClosed || requestId != _latestRequest) {
        return;
      }
      final fallback = _repository.resetToStarterPack();
      emit(
        _buildReady(
          catalog: fallback,
          importError: 'Could not load initial catalog: $error',
        ),
      );
    }
  }

  /// Updates the free-text search [query] and recomputes matching cards.
  void setSearchQuery(String query) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, query: query));
    }
  }

  /// Updates the active [color] filter (`null` clears the color filter).
  void setColorFilter(CardColor? color) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedColor: () => color));
    }
  }

  /// Updates the active card [type] filter (`null` clears the type filter).
  void setTypeFilter(CardType? type) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedType: () => type));
    }
  }

  /// Updates the active energy [cost] filter (`null` clears the cost filter).
  void setCostFilter(int? cost) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedCost: () => cost));
    }
  }

  /// Updates the active source [packId] filter (`null` clears it).
  void setPackFilter(String? packId) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedPackId: () => packId));
    }
  }

  /// Updates the active printed [keyword] filter (`null` clears it).
  void setKeywordFilter(CardKeyword? keyword) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedKeyword: () => keyword));
    }
  }

  /// Updates the active card [attribute] filter (`null` clears it).
  void setAttributeFilter(CardAttribute? attribute) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedAttribute: () => attribute));
    }
  }

  /// Updates the active card [trait] filter (`null` clears it).
  void setTraitFilter(String? trait) {
    if (state case final CatalogReady ready) {
      emit(_copyWithFilters(ready, selectedTrait: () => trait));
    }
  }

  /// Clears all active search and facet filters while keeping the active pack.
  void clearFilters() {
    if (state case final CatalogReady ready) {
      emit(_buildReady(catalog: ready.catalog, importError: ready.importError));
    }
  }

  /// Clears any displayed [CatalogReady.importError].
  void clearImportError() {
    if (state case final CatalogReady ready when ready.importError != null) {
      emit(_copyWithFilters(ready, importError: () => null));
    }
  }

  /// Parses [jsonText] as a [CardPackManifest] and activates it on success.
  ///
  /// On failure, preserves the current catalog (or loads the starter pack if
  /// not yet loaded) and emits a [CatalogReady] state with
  /// [CatalogReady.importError] set.
  Future<void> importPackJson(String jsonText) async {
    final requestId = ++_latestRequest;
    try {
      final catalog = await _repository.loadPackFromJson(jsonText);
      if (isClosed || requestId != _latestRequest) {
        return;
      }
      emit(_buildReady(catalog: catalog));
    } on FormatException catch (error) {
      if (isClosed || requestId != _latestRequest) {
        return;
      }
      _emitImportError(error.message);
    } on Exception catch (error) {
      if (isClosed || requestId != _latestRequest) {
        return;
      }
      _emitImportError(error.toString());
    }
  }

  /// Restores the built-in zero-IP starter pack and clears filters and errors.
  void resetToStarter() {
    _latestRequest++;
    final catalog = _repository.resetToStarterPack();
    emit(_buildReady(catalog: catalog));
  }

  void _emitImportError(String message) {
    final current = state;
    if (current is CatalogReady) {
      emit(_copyWithFilters(current, importError: () => message));
      return;
    }
    final fallback = _repository.resetToStarterPack();
    emit(_buildReady(catalog: fallback, importError: message));
  }

  CatalogReady _copyWithFilters(
    CatalogReady ready, {
    String? query,
    CardColor? Function()? selectedColor,
    CardType? Function()? selectedType,
    int? Function()? selectedCost,
    String? Function()? selectedPackId,
    CardKeyword? Function()? selectedKeyword,
    CardAttribute? Function()? selectedAttribute,
    String? Function()? selectedTrait,
    String? Function()? importError,
  }) => _buildReady(
    catalog: ready.catalog,
    query: query ?? ready.query,
    selectedColor: selectedColor != null
        ? selectedColor()
        : ready.selectedColor,
    selectedType: selectedType != null ? selectedType() : ready.selectedType,
    selectedCost: selectedCost != null ? selectedCost() : ready.selectedCost,
    selectedPackId: selectedPackId != null
        ? selectedPackId()
        : ready.selectedPackId,
    selectedKeyword: selectedKeyword != null
        ? selectedKeyword()
        : ready.selectedKeyword,
    selectedAttribute: selectedAttribute != null
        ? selectedAttribute()
        : ready.selectedAttribute,
    selectedTrait: selectedTrait != null
        ? selectedTrait()
        : ready.selectedTrait,
    importError: importError != null ? importError() : ready.importError,
  );

  CatalogReady _buildReady({
    required CardCatalog catalog,
    String query = '',
    CardColor? selectedColor,
    CardType? selectedType,
    int? selectedCost,
    String? selectedPackId,
    CardKeyword? selectedKeyword,
    CardAttribute? selectedAttribute,
    String? selectedTrait,
    String? importError,
  }) {
    final normalizedTrait = selectedTrait?.trim().toLowerCase();
    final filtered = [
      for (final card in catalog.search(
        query: query,
        color: selectedColor,
        type: selectedType,
        cost: selectedCost,
      ))
        if ((selectedPackId == null ||
                catalog.packIdFor(card.id) == selectedPackId) &&
            (selectedKeyword == null ||
                card.keywords.contains(selectedKeyword)) &&
            (selectedAttribute == null ||
                card.attributes.contains(selectedAttribute)) &&
            (normalizedTrait == null ||
                normalizedTrait.isEmpty ||
                card.traits.any(
                  (trait) => trait.trim().toLowerCase() == normalizedTrait,
                )))
          card,
    ];
    return CatalogReady(
      catalog: catalog,
      query: query,
      selectedColor: selectedColor,
      selectedType: selectedType,
      selectedCost: selectedCost,
      selectedPackId: selectedPackId,
      selectedKeyword: selectedKeyword,
      selectedAttribute: selectedAttribute,
      selectedTrait: selectedTrait,
      filteredCards: filtered,
      importError: importError,
      homeCatalog: _home,
    );
  }
}
