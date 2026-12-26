import 'dart:convert';
import 'dart:math';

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

/// Offline [DeckRepository] pre-seeded with the 6 legal built-in EX01 starter
/// decks (plus the EX02 Tidebreak starter deck when the catalog contains it) so
/// solo play and deck building work immediately without a server.
///
/// The player's own decks, and what they changed about the starter decks, stay
/// in the storage of the device. Starter decks as they come are not stored, so
/// that a later version can add or fix some.
final class LocalDeckRepository implements DeckRepository {
  /// Creates a local repository seeded with [initialDecks], or all built-in
  /// starter decks available in [catalog] when [initialDecks] is omitted.
  ///
  /// Without a [storage], changes last until the app closes. [storageName]
  /// separates decks that belong to different accounts.
  LocalDeckRepository({
    CardCatalog? catalog,
    List<SavedDeckDto>? initialDecks,
    DateTime Function()? clock,
    AppStorage? storage,
    this.storageName = 'decks',
  }) : _catalog = catalog ?? buildStarterCatalog(),
       _clock = clock ?? DateTime.now,
       _storage = storage ?? MemoryAppStorage() {
    _seed = initialDecks ?? _buildDefaultStarterDtos(_catalog, _clock());
  }

  static const _idPrefix = 'local-deck-';

  /// Where in the storage the decks are.
  final String storageName;

  final CardCatalog _catalog;
  final DateTime Function() _clock;
  final AppStorage _storage;
  late final List<SavedDeckDto> _seed;

  /// The decks that the player has made or changed.
  List<SavedDeckDto> get ownDecks => List.unmodifiable(_read().own);

  /// Whether [id] is the name of a deck on this device, and not of one in an
  /// account.
  bool isLocalId(String id) => id.startsWith(_idPrefix) || isSeedId(id);

  /// Whether [id] is the name of a starter deck.
  bool isSeedId(String id) => _seed.any((deck) => deck.id == id);

  /// The cards that decks are checked against.
  CardCatalog get catalog => _catalog;

  /// Forgets what the player made or changed under [id]. Unlike after
  /// [deleteDeck], a starter deck is then back as it was. With [ifSavedAt], only
  /// if nobody has saved it again since.
  void forgetOwn(String id, {DateTime? ifSavedAt}) {
    final kept = _read();
    kept.own.removeWhere(
      (deck) =>
          deck.id == id && (ifSavedAt == null || deck.updatedAt == ifSavedAt),
    );
    _write(kept);
  }

  /// Read each time, because another tab can have changed it.
  _KeptDecks _read() {
    final kept = _KeptDecks.decode(_storage.read(storageName));
    return _KeptDecks([
      for (final deck in kept.own)
        SavedDeckDto(
          id: deck.id,
          name: deck.name,
          leaderId: deck.leaderId,
          mainDeck: deck.mainDeck,
          // The cards can be others than when it was saved.
          isValid: validateDeck(deck.toDeckList(), _catalog).isEmpty,
          updatedAt: deck.updatedAt,
        ),
    ], kept.deletedSeedIds);
  }

  bool _write(_KeptDecks kept) => _storage.write(storageName, kept.encode());

  List<SavedDeckDto> _merge(_KeptDecks kept) => [
    for (final seed in _seed)
      if (!kept.deletedSeedIds.contains(seed.id))
        kept.own.where((deck) => deck.id == seed.id).firstOrNull ?? seed,
    for (final deck in kept.own)
      if (!_seed.any((seed) => seed.id == deck.id)) deck,
  ];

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
      Ok(List<SavedDeckDto>.unmodifiable(_merge(_read())));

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
    final kept = _read();
    final id = request.id ?? _newId();
    final saved = SavedDeckDto(
      id: id,
      name: deckList.name,
      leaderId: deckList.leaderId,
      mainDeck: deckList.mainDeck,
      isValid: isValid,
      updatedAt: _clock().toUtc(),
    );

    final index = kept.own.indexWhere((deck) => deck.id == id);
    if (index >= 0) {
      kept.own[index] = saved;
    } else {
      kept.own.add(saved);
    }
    kept.deletedSeedIds.remove(id);
    if (!_write(kept)) {
      return Err(
        ApiError(
          code: .internalError,
          message:
              'This browser has no room for it. Export the deck and keep the '
              'text somewhere else.',
        ),
      );
    }
    return Ok(saved);
  }

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) async {
    final kept = _read();
    if (!_merge(kept).any((deck) => deck.id == id)) {
      return Err(ApiError(code: .notFound, message: 'Deck "$id" not found.'));
    }
    kept.own.removeWhere((deck) => deck.id == id);
    if (_seed.any((deck) => deck.id == id)) {
      kept.deletedSeedIds.add(id);
    }
    return _write(kept)
        ? const Ok(EmptyPayload())
        : Err(
            ApiError(
              code: .internalError,
              message: 'This browser does not allow changes to its storage.',
            ),
          );
  }

  /// Never one that was there before: another tab may still show that deck.
  static String _newId() {
    final random = Random();
    return '$_idPrefix${[for (var i = 0; i < 3; i++) random.nextInt(0xFFFFFFFF).toRadixString(36)].join()}';
  }
}

/// What [LocalDeckRepository] stores.
class _KeptDecks(
  final List<SavedDeckDto> own,
  final Set<String> deletedSeedIds,
) {
  /// Reads what [encode] wrote. A deck that this version cannot read is left
  /// out, and anything else unreadable counts as nothing.
  factory _KeptDecks.decode(String? text) {
    final own = <SavedDeckDto>[];
    final deleted = <String>{};
    if (_tryRead(() => jsonDecode(text ?? '')) case {
      'own': final List<Object?> decks,
      'deleted': final List<Object?> ids,
    }) {
      for (final deck in decks) {
        final read = _tryRead(
          () => SavedDeckDto.fromJson(deck! as Map<String, Object?>),
        );
        if (read != null) {
          own.add(read);
        }
      }
      deleted.addAll(ids.whereType());
    }
    return _KeptDecks(own, deleted);
  }

  String encode() => jsonEncode({
    'own': [for (final deck in own) deck.toJson()],
    'deleted': [...deletedSeedIds],
  });

  static T? _tryRead<T>(T Function() read) {
    try {
      return read();
      // Not what this app wrote, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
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
