import 'dart:convert';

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
  Future<CardCatalog> loadPackFromJson(String jsonText) => Future.sync(() {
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

    if (decoded is! Map) {
      throw const FormatException('Card pack JSON root must be a JSON object.');
    }

    final jsonMap = <String, Object?>{
      for (final entry in decoded.entries) entry.key.toString(): entry.value,
    };

    final CardPackManifest manifest;
    try {
      manifest = CardPackManifest.fromJson(jsonMap);
      // CardPackManifest.fromJson reports schema violations as ArgumentError.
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

    return CardCatalog.fromManifest(manifest);
  });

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
