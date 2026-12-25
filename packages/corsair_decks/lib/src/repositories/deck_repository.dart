import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart' as protocol;
import 'package:corsair_protocol/corsair_protocol.dart'
    show DeleteDeckRequest, SaveDeckRequest, SavedDeckDto;
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Persistence contract for loading, saving, and deleting Corsair decks.
abstract interface class DeckRepository {
  /// Lists all saved decks available to the player.
  Future<ApiResult<List<SavedDeckDto>>> listDecks();

  /// Creates or updates a saved deck.
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request);

  /// Deletes the saved deck with [id].
  Future<ApiResult<EmptyPayload>> deleteDeck(String id);
}

/// Calls the Corsair backend deck endpoints through [_api].
final class const ApiDeckRepository(final ApiClient _api)
    implements DeckRepository {
  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() async {
    final result = await _api.call(protocol.listDecks, const EmptyPayload());
    return result.map((response) => response.decks);
  }

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) =>
      _api.call(protocol.saveDeck, request);

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) =>
      _api.call(protocol.deleteDeck, DeleteDeckRequest(id: id));
}

/// Offline, in-memory [DeckRepository] pre-seeded with the 6 legal built-in
/// EX01 starter decks (plus the EX02 Tidebreak starter deck when the catalog
/// contains it) so solo play and deck building work immediately without a
/// server.
final class LocalDeckRepository implements DeckRepository {
  /// Creates a local repository seeded with [initialDecks], or all built-in
  /// starter decks available in [catalog] when [initialDecks] is omitted.
  LocalDeckRepository({
    CardCatalog? catalog,
    List<SavedDeckDto>? initialDecks,
    DateTime Function()? clock,
  }) : _catalog = catalog ?? buildStarterCatalog(),
       _clock = clock ?? DateTime.now {
    final seed = initialDecks ?? _buildDefaultStarterDtos(_catalog, _clock());
    _decks.addAll(seed);
  }

  final CardCatalog _catalog;
  final DateTime Function() _clock;
  final List<SavedDeckDto> _decks = [];
  int _nextId = 1;

  static List<SavedDeckDto> _buildDefaultStarterDtos(
    CardCatalog catalog,
    DateTime timestamp,
  ) {
    final utc = timestamp.toUtc();
    final ex02Starter = buildEx02StarterDeck();
    return [
      for (final color in CardColor.values) _starterDtoFor(color, catalog, utc),
      if (catalog[ex02Starter.leaderId] != null)
        SavedDeckDto(
          id: 'starter-ex02-tidebreak',
          name: ex02Starter.name,
          leaderId: ex02Starter.leaderId,
          mainDeck: ex02Starter.mainDeck,
          isValid: validateDeck(ex02Starter, catalog).isEmpty,
          updatedAt: utc,
        ),
    ];
  }

  static SavedDeckDto _starterDtoFor(
    CardColor color,
    CardCatalog catalog,
    DateTime utc,
  ) {
    final starter = buildStarterDeck(color);
    return SavedDeckDto(
      id: 'starter-${color.name}',
      name: starter.name,
      leaderId: starter.leaderId,
      mainDeck: starter.mainDeck,
      isValid: validateDeck(starter, catalog).isEmpty,
      updatedAt: utc,
    );
  }

  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() async =>
      Ok(List<SavedDeckDto>.unmodifiable(_decks));

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) async {
    final trimmedName = request.name.trim();
    if (trimmedName.isEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Deck name must not be empty.',
        ),
      );
    }
    final deckList = DeckList(
      name: trimmedName,
      leaderId: request.leaderId.trim().toUpperCase(),
      mainDeck: request.mainDeck,
    );
    final isValid = validateDeck(deckList, _catalog).isEmpty;
    final id = request.id ?? 'local-deck-${_nextId++}';
    final saved = SavedDeckDto(
      id: id,
      name: deckList.name,
      leaderId: deckList.leaderId,
      mainDeck: deckList.mainDeck,
      isValid: isValid,
      updatedAt: _clock().toUtc(),
    );

    final index = _decks.indexWhere((deck) => deck.id == id);
    if (index >= 0) {
      _decks[index] = saved;
    } else {
      _decks.add(saved);
    }
    return Ok(saved);
  }

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) async {
    final index = _decks.indexWhere((deck) => deck.id == id);
    if (index < 0) {
      return Err(ApiError(code: .notFound, message: 'Deck "$id" not found.'));
    }
    _decks.removeAt(index);
    return const Ok(EmptyPayload());
  }
}

/// Test double for [DeckRepository] backed by [LocalDeckRepository] with
/// optional error injection for list, save, and delete calls.
final class FakeDeckRepository implements DeckRepository {
  /// Creates a fake repository pre-seeded with the 6 legal starter decks
  /// unless [initialDecks] is provided.
  FakeDeckRepository({
    CardCatalog? catalog,
    List<SavedDeckDto>? initialDecks,
    DateTime Function()? clock,
    this.listError,
    this.saveError,
    this.deleteError,
  }) : _local = LocalDeckRepository(
         catalog: catalog,
         initialDecks: initialDecks,
         clock: clock,
       );

  final LocalDeckRepository _local;

  /// When non-null, [listDecks] returns this error instead of reading local
  /// decks.
  ApiError? listError;

  /// When non-null, [saveDeck] returns this error instead of saving.
  ApiError? saveError;

  /// When non-null, [deleteDeck] returns this error instead of deleting.
  ApiError? deleteError;

  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() {
    if (listError case final error?) {
      return Future.value(Err(error));
    }
    return _local.listDecks();
  }

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) {
    if (saveError case final error?) {
      return Future.value(Err(error));
    }
    return _local.saveDeck(request);
  }

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) {
    if (deleteError case final error?) {
      return Future.value(Err(error));
    }
    return _local.deleteDeck(id);
  }
}
