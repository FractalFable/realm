# packages/corsair_protocol

- **Purpose**: Pure-Dart wire DTOs, typed `Endpoint` constants, and match WebSocket message contracts for Corsair.
- **Allowed deps**: `corsair_core`, `meta`, `realm_core`, `realm_protocol` only (never Flutter, never `dart:io`, never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/corsair_protocol.dart` (`CorsairConfigDto`, `getCorsairConfig`, `CardPackResponse`, `getCardPack`, `RegisterPlayerRequest`, `PlayerProfileDto`, `LeaderboardEntryDto`, `GetLeaderboardRequest`, `LeaderboardResponse`, `registerPlayer`, `getMyProfile`, `updateMyProfile`, `getLeaderboard`, `SavedDeckDto`, `listDecks`, `saveDeck`, `deleteDeck`, `CardListsDto`, `ChangeCardListsRequest`, `getCardLists`, `changeCardLists`, `RoomSummaryDto`, `listRooms`, `createRoom`, `joinRoom`, `leaveRoom`, `enqueueMatchmaking`, `cancelMatchmaking`, `getMatchmakingStatus`, `LiveMatchSummaryDto`, `LiveMatchListResponse`, `ActiveMatchSummaryDto`, `ActiveMatchResponse`, `listLiveMatches`, `getMyActiveMatch`, `ReplaySummaryDto`, `listReplays`, `getReplay`, `MatchEmote`, `MatchClientMessage`, `MatchServerMessage`, `matchWebSocketPath`, `CorsairLiveEvents`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_protocol`.
- **Invariants**: No codegen; strict enum decoding; zero hardcoded `http(s)://` URLs; password requests never print secrets in `toString()`; zero copyrighted/trademarked terms.
- **Tier**: Tier 3 (`packages/*_protocol/**`; shared client/server wire contracts).
