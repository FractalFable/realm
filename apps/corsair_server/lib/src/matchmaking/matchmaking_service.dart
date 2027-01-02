import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../decks/deck_service.dart';
import '../matches/match_service.dart';
import '../profiles/profile_service.dart';
import 'matchmaking_repository.dart';

/// Application service for Casual and Ranked matchmaking.
class MatchmakingService(
  final MatchmakingRepository _repository,
  final DeckService _decks,
  final MatchService _matches,
  final ProfileService _profiles, {
  final DateTime Function() clock = DateTime.now,
  final void Function()? onUpdated,
}) {
  /// Takes everyone out of the queue whose deck is not legal any more, because
  /// nobody could be matched with them. See `CorsairDatabase.adaptToCards`.
  /// Everybody here plays in the usual format.
  Future<void> dropIllegalDecks() async {
    final waiting = await _repository.waitingDecks();
    for (final MapEntry(key: accountId, value: deck) in waiting.entries) {
      if (!_decks.isLegal(deck, formatId: _formatId)) {
        await _repository.cancel(accountId);
      }
    }
  }

  String? get _formatId => _decks.formatFor(null).valueOrNull;

  /// Validates the player's deck and enters the matchmaking queue, pairing
  /// immediately if a compatible opponent is waiting in the same mode.
  Future<ApiResult<MatchmakingStatusDto>> enqueue({
    required String accountId,
    required String email,
    required EnqueueMatchmakingRequest request,
  }) async {
    if (await _matches.findActiveMatchForAccount(accountId) != null) {
      return Err(
        ApiError(
          code: .conflict,
          message:
              'Finish or rejoin your active match before starting another.',
        ),
      );
    }
    final deckResult = await _decks.loadValidOwnedDeck(
      accountId,
      request.deckId,
      formatId: _formatId,
    );
    switch (deckResult) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final deck):
        final profile = await _profiles.getOrCreateProfile(
          accountId: accountId,
          email: email,
        );
        final mmr = request.mode == .ranked
            ? profile.mmrRanked
            : profile.mmrCasual;
        final result = await _repository.enqueue(
          accountId: accountId,
          mode: request.mode,
          deck: deck,
          mmr: mmr,
          now: clock().toUtc(),
          createMatchInTx:
              (
                tx, {
                required p1AccountId,
                required p1Deck,
                required p2AccountId,
                required p2Deck,
              }) => _matches.insertValidatedMatch(
                tx,
                mode: request.mode.name,
                p1AccountId: p1AccountId,
                p2AccountId: p2AccountId,
                p1Deck: p1Deck,
                p2Deck: p2Deck,
                allowSpectators: true,
              ),
        );
        if (result case Ok(:final value)) {
          if (value.matchedMatchId case final matchId?) {
            await _matches.loadMatch(matchId);
          }
          onUpdated?.call();
        }
        return result;
    }
  }

  /// Removes [accountId] from the matchmaking queue.
  Future<MatchmakingStatusDto> cancel(String accountId) async {
    await _repository.cancel(accountId);
    onUpdated?.call();
    return const MatchmakingStatusDto(inQueue: false);
  }

  /// Checks [accountId]'s matchmaking ticket or matched game ID.
  Future<MatchmakingStatusDto> status(String accountId) =>
      _repository.status(accountId);
}
