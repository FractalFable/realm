import 'package:corsair_core/corsair_core.dart';

/// Source of [CardCatalog] data for Corsair card browsing and pack imports.
abstract class CatalogRepository {
  /// Creates a [CatalogRepository].
  const CatalogRepository();

  /// Loads the initial card catalog when the catalog screen starts.
  Future<CardCatalog> loadInitialCatalog();

  /// Parses and validates an external card pack manifest from [jsonText].
  ///
  /// Throws a [FormatException] if [jsonText] is malformed, violates
  /// [CardPackManifest] invariants, or contains zero cards.
  Future<CardCatalog> loadPackFromJson(String jsonText);

  /// Returns a fresh instance of the built-in zero-IP starter catalog.
  CardCatalog resetToStarterPack();
}

/// Default local repository backed by [buildStarterCatalog] and runtime JSON
/// card pack manifest parsing.
final class DefaultCatalogRepository extends CatalogRepository {
  /// Creates a [DefaultCatalogRepository].
  const DefaultCatalogRepository();

  @override
  Future<CardCatalog> loadInitialCatalog() =>
      Future.value(buildStarterCatalog());

  @override
  Future<CardCatalog> loadPackFromJson(String jsonText) => Future.sync(
    () => CardCatalog.fromManifest(CardPackManifest.parse(jsonText)),
  );

  @override
  CardCatalog resetToStarterPack() => buildStarterCatalog();
}

/// Configurable in-memory [CatalogRepository] for unit and widget tests.
final class FakeCatalogRepository extends CatalogRepository {
  /// Creates a [FakeCatalogRepository].
  ///
  /// Defaults to [buildStarterCatalog] and [DefaultCatalogRepository]'s JSON
  /// parser when custom handlers are not supplied.
  const FakeCatalogRepository({
    this.initialCatalog,
    this.starterCatalog,
    this.onLoadInitial,
    this.onLoadPackFromJson,
  });

  /// Optional catalog returned by [loadInitialCatalog].
  final CardCatalog? initialCatalog;

  /// Optional catalog returned by [resetToStarterPack].
  final CardCatalog? starterCatalog;

  /// Optional async override for [loadInitialCatalog].
  final Future<CardCatalog> Function()? onLoadInitial;

  /// Optional async override for [loadPackFromJson].
  final Future<CardCatalog> Function(String jsonText)? onLoadPackFromJson;

  @override
  Future<CardCatalog> loadInitialCatalog() {
    if (onLoadInitial case final loader?) {
      return loader();
    }
    return Future.value(initialCatalog ?? buildStarterCatalog());
  }

  @override
  Future<CardCatalog> loadPackFromJson(String jsonText) {
    if (onLoadPackFromJson case final loader?) {
      return loader(jsonText);
    }
    return const DefaultCatalogRepository().loadPackFromJson(jsonText);
  }

  @override
  CardCatalog resetToStarterPack() =>
      starterCatalog ?? initialCatalog ?? buildStarterCatalog();
}
