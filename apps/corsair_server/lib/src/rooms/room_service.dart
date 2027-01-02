import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../decks/deck_service.dart';
import '../matches/match_service.dart';
import '../profiles/profile_service.dart';
import 'room_repository.dart';

/// Application service for public and private multiplayer rooms.
class RoomService(
  final RoomRepository _repository,
  final DeckService _decks,
  final MatchService _matches,
  final ProfileService _profiles, {
  final Duration staleRoomTtl = const Duration(minutes: 30),
  final DateTime Function() clock = DateTime.now,
  final void Function()? onChanged,
}) {
  static const _activeMatchMessage =
      'Finish or rejoin your active match before starting another.';

  /// Closes the waiting rooms whose host has a deck that is not legal any more.
  /// See `CorsairDatabase.adaptToCards`.
  Future<void> closeIllegalDecks() async {
    final waiting = await _repository.waitingDecks();
    for (final (:roomId, :deck, :formatId) in waiting) {
      if (!_decks.isLegal(deck, formatId: formatId)) {
        await _repository.closeWaiting(roomId);
      }
    }
  }

  Future<void> _expireStaleRooms() async {
    final expired = await _repository.expireWaitingOlderThan(
      clock().toUtc().subtract(staleRoomTtl),
    );
    if (expired > 0) {
      onChanged?.call();
    }
  }

  /// Lists visible rooms for [accountId].
  Future<RoomListResponse> listRooms(String accountId) async {
    await _expireStaleRooms();
    return RoomListResponse(rooms: await _repository.listVisibleFor(accountId));
  }

  /// Creates a new waiting room after validating the host's deck.
  Future<ApiResult<RoomSummaryDto>> createRoom({
    required String accountId,
    required String email,
    required CreateRoomRequest request,
  }) async {
    final title = request.title.trim();
    if (title.isEmpty || title.length > 80) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Room title must be 1 to 80 characters.',
          fieldErrors: const {'title': 'invalid'},
        ),
      );
    }
    await _expireStaleRooms();
    if (await _matches.findActiveMatchForAccount(accountId) != null) {
      return Err(ApiError(code: .conflict, message: _activeMatchMessage));
    }
    final String? formatId;
    switch (_decks.formatFor(request.formatId)) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        formatId = value;
    }
    await _profiles.getOrCreateProfile(accountId: accountId, email: email);
    final deckResult = await _decks.loadValidOwnedDeck(
      accountId,
      request.deckId,
      formatId: formatId,
    );
    switch (deckResult) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final deck):
        final created = await _repository.create(
          hostAccountId: accountId,
          title: title,
          visibility: request.visibility,
          hostDeck: deck,
          allowSpectators: request.allowSpectators,
          allowCoach: request.allowCoach,
          formatId: formatId,
          createdAt: clock().toUtc(),
        );
        onChanged?.call();
        return created;
    }
  }

  /// Joins a room by its 6-character code, validating both decks, the guest's
  /// also in the format of the room, and launching an authoritative match.
  Future<ApiResult<RoomSummaryDto>> joinRoom({
    required String accountId,
    required String email,
    required JoinRoomRequest request,
  }) async {
    final code = request.code.trim().toUpperCase();
    if (code.isEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Enter a room code.',
          fieldErrors: const {'code': 'required'},
        ),
      );
    }
    await _expireStaleRooms();
    if (await _matches.findActiveMatchForAccount(accountId) != null) {
      return Err(ApiError(code: .conflict, message: _activeMatchMessage));
    }
    await _profiles.getOrCreateProfile(accountId: accountId, email: email);
    final deckResult = await _decks.loadValidOwnedDeck(
      accountId,
      request.deckId,
    );
    switch (deckResult) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final guestDeck):
        final joined = await _repository.joinByCode(
          code: code,
          guestAccountId: accountId,
          guestDeck: guestDeck,
          createMatchInTx:
              (
                tx, {
                required hostAccountId,
                required hostDeck,
                required guestAccountId,
                required guestDeck,
                required allowSpectators,
                required allowCoach,
                required formatId,
              }) async =>
                  switch (_decks.refuse(guestDeck, formatId: formatId)) {
                    final error? => Err(error),
                    // The deck of the host fitted when the room opened.
                    null => await _matches.insertValidatedMatch(
                      tx,
                      mode: 'room',
                      p1AccountId: hostAccountId,
                      p2AccountId: guestAccountId,
                      p1Deck: hostDeck,
                      p2Deck: guestDeck,
                      allowSpectators: allowSpectators,
                      allowCoach: allowCoach,
                    ),
                  },
        );
        if (joined case Ok(:final value)) {
          if (value.matchId case final matchId?) {
            await _matches.loadMatch(matchId);
          }
          onChanged?.call();
        }
        return joined;
    }
  }

  /// Leaves or closes a waiting room.
  Future<ApiResult<EmptyPayload>> leaveRoom({
    required String accountId,
    required String roomId,
  }) async {
    final result = await _repository.leave(
      roomId: roomId,
      accountId: accountId,
    );
    if (result.isOk) {
      onChanged?.call();
    }
    return result;
  }
}
