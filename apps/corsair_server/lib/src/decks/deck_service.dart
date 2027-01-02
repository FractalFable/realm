import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'deck_repository.dart';

/// Application service for cloud deck storage and server-authoritative
/// constructed deck legality validation.
class DeckService(
  final DeckRepository _repository,
  final CardCatalog _catalog, {
  final DateTime Function() clock = DateTime.now,
}) {
  /// Lists all decks belonging to [accountId].
  Future<DeckListResponse> listDecks(String accountId) async =>
      DeckListResponse(decks: await _repository.listByOwner(accountId));

  /// Creates or updates a deck with server-computed [SavedDeckDto.isValid].
  Future<ApiResult<SavedDeckDto>> saveDeck(
    String accountId,
    SaveDeckRequest request,
  ) async {
    final name = request.name.trim();
    if (name.isEmpty || name.length > 80) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Deck name must be 1 to 80 characters.',
          fieldErrors: const {'name': 'invalid'},
        ),
      );
    }
    final leaderId = request.leaderId.trim().toUpperCase();
    final deckList = DeckList(
      name: name,
      leaderId: leaderId,
      mainDeck: request.mainDeck,
    );
    final isValid = validateDeck(deckList, _catalog).isEmpty;
    final now = clock().toUtc();

    final id = request.id;
    if (id == null) {
      final created = await _repository.create(
        ownerAccountId: accountId,
        name: name,
        leaderId: leaderId,
        mainDeck: request.mainDeck,
        isValid: isValid,
        now: now,
      );
      return Ok(created);
    }

    final existing = await _repository.findById(id);
    if (existing == null) {
      return Err(ApiError(code: .notFound, message: 'Deck not found.'));
    }
    if (existing.ownerAccountId != accountId) {
      return Err(
        ApiError(code: .forbidden, message: 'You do not own this deck.'),
      );
    }
    final updated = await _repository.update(
      id: id,
      ownerAccountId: accountId,
      name: name,
      leaderId: leaderId,
      mainDeck: request.mainDeck,
      isValid: isValid,
      now: now,
    );
    return updated == null
        ? Err(ApiError(code: .notFound, message: 'Deck not found.'))
        : Ok(updated);
  }

  /// Deletes [deckId] if owned by [accountId].
  Future<ApiResult<EmptyPayload>> deleteDeck(
    String accountId,
    String deckId,
  ) async {
    final existing = await _repository.findById(deckId);
    if (existing == null) {
      return Err(ApiError(code: .notFound, message: 'Deck not found.'));
    }
    if (existing.ownerAccountId != accountId) {
      return Err(
        ApiError(code: .forbidden, message: 'You do not own this deck.'),
      );
    }
    await _repository.delete(id: deckId, ownerAccountId: accountId);
    return const Ok(EmptyPayload());
  }

  /// What keeps [deck] from being played with the server's active
  /// [CardCatalog], or `null`. With [formatId], it also has to fit that format
  /// as it is today. One that is gone from the cards forbids nothing.
  String? problemOf(DeckList deck, {String? formatId}) => validateDeck(
    deck,
    _catalog,
    format: formatId == null
        ? null
        : _catalog.formatById(formatId, now: clock()),
  ).firstOrNull?.message;

  /// Whether [deck] can be played, as in [problemOf].
  bool isLegal(DeckList deck, {String? formatId}) =>
      problemOf(deck, formatId: formatId) == null;

  /// The format for which a player asks with [formatId]. Without one, it is the
  /// usual one, or `null` if these cards have none.
  ApiResult<String?> formatFor(String? formatId) {
    if (formatId == null) {
      return Ok(_catalog.defaultFormat(clock())?.id);
    }
    final format = _catalog.formatById(formatId, now: clock());
    return format == null
        ? Err(
            ApiError(
              code: .validationFailed,
              message: 'This server does not know that format.',
              fieldErrors: const {'formatId': 'unknown'},
            ),
          )
        : Ok(format.id);
  }

  ApiError _refusal(String problem) => ApiError(
    code: .validationFailed,
    message: 'Deck is not legal: $problem',
    fieldErrors: const {'deckId': 'invalidDeck'},
  );

  /// Why [deck] cannot be played in the format with [formatId], or `null`.
  ApiError? refuse(DeckList deck, {required String? formatId}) =>
      switch (problemOf(deck, formatId: formatId)) {
        null => null,
        final problem => _refusal(problem),
      };

  /// Loads a deck owned by [accountId], or one of [CardCatalog.readyDecks],
  /// which everyone can play, and verifies it is currently legal
  /// against the server's active [CardCatalog], and in the format with
  /// [formatId] if there is one.
  Future<ApiResult<DeckList>> loadValidOwnedDeck(
    String accountId,
    String deckId, {
    String? formatId,
  }) async {
    final DeckList deckList;
    if (_catalog.readyDecks[deckId] case final ready?) {
      deckList = ready;
    } else {
      final existing = await _repository.findById(deckId);
      if (existing == null) {
        return Err(ApiError(code: .notFound, message: 'Deck not found.'));
      }
      if (existing.ownerAccountId != accountId) {
        return Err(
          ApiError(code: .forbidden, message: 'You do not own this deck.'),
        );
      }
      deckList = existing.deck.toDeckList();
    }
    return switch (refuse(deckList, formatId: formatId)) {
      null => Ok(deckList),
      final error => Err(error),
    };
  }
}
