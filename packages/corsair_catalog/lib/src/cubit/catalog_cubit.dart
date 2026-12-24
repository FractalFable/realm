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
      emit(
        _buildReady(
          catalog: ready.catalog,
          query: query,
          selectedColor: ready.selectedColor,
          selectedType: ready.selectedType,
          selectedCost: ready.selectedCost,
          importError: ready.importError,
        ),
      );
    }
  }

  /// Updates the active [color] filter (`null` clears the color filter).
  void setColorFilter(CardColor? color) {
    if (state case final CatalogReady ready) {
      emit(
        _buildReady(
          catalog: ready.catalog,
          query: ready.query,
          selectedColor: color,
          selectedType: ready.selectedType,
          selectedCost: ready.selectedCost,
          importError: ready.importError,
        ),
      );
    }
  }

  /// Updates the active card [type] filter (`null` clears the type filter).
  void setTypeFilter(CardType? type) {
    if (state case final CatalogReady ready) {
      emit(
        _buildReady(
          catalog: ready.catalog,
          query: ready.query,
          selectedColor: ready.selectedColor,
          selectedType: type,
          selectedCost: ready.selectedCost,
          importError: ready.importError,
        ),
      );
    }
  }

  /// Updates the active energy [cost] filter (`null` clears the cost filter).
  void setCostFilter(int? cost) {
    if (state case final CatalogReady ready) {
      emit(
        _buildReady(
          catalog: ready.catalog,
          query: ready.query,
          selectedColor: ready.selectedColor,
          selectedType: ready.selectedType,
          selectedCost: cost,
          importError: ready.importError,
        ),
      );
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
      emit(
        _buildReady(
          catalog: ready.catalog,
          query: ready.query,
          selectedColor: ready.selectedColor,
          selectedType: ready.selectedType,
          selectedCost: ready.selectedCost,
        ),
      );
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
      emit(
        _buildReady(
          catalog: current.catalog,
          query: current.query,
          selectedColor: current.selectedColor,
          selectedType: current.selectedType,
          selectedCost: current.selectedCost,
          importError: message,
        ),
      );
      return;
    }
    final fallback = _repository.resetToStarterPack();
    emit(_buildReady(catalog: fallback, importError: message));
  }

  CatalogReady _buildReady({
    required CardCatalog catalog,
    String query = '',
    CardColor? selectedColor,
    CardType? selectedType,
    int? selectedCost,
    String? importError,
  }) => CatalogReady(
    catalog: catalog,
    query: query,
    selectedColor: selectedColor,
    selectedType: selectedType,
    selectedCost: selectedCost,
    filteredCards: catalog.search(
      query: query,
      color: selectedColor,
      type: selectedType,
      cost: selectedCost,
    ),
    importError: importError,
  );
}
