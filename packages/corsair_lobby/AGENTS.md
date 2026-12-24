# packages/corsair_lobby

- **Purpose**: Public rooms, private room codes, Casual/Ranked matchmaking queue, and replay browser for Corsair.
- **Allowed deps**: `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`. Never import any other `corsair_<feature>` package.
- **Public API**: `lib/corsair_lobby.dart` (`LobbyRepository`, `ApiLobbyRepository`, `FakeLobbyRepository`, `lobbyLiveUpdatesPath`, `LobbyCubit`, `LobbyState`, `LobbyLoading`, `LobbyReady`, `LobbyFailure`, `CorsairLobbyScreen`, `CreateRoomDraft`, `showCreateRoomDialog`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_lobby`.
- **Invariants**:
  - Live WebSocket signals on `/api/v1/ws` are refresh hints only (`CorsairLiveEvents.roomsChanged`, `CorsairLiveEvents.matchmakingUpdated`, `LiveConnected`); authoritative room, queue, and replay state is always refetched over typed `corsair_protocol` endpoints.
  - `LobbyCubit` cancels its `liveSignals()` subscription in `close()` and guards every `emit()` after async boundaries with `isClosed`.
  - Only server-validated decks (`SavedDeckDto.isValid == true`) may be selected for matchmaking or room creation/joining; when none are valid, actions stay disabled and the deck builder shortcut is offered.
  - Zero copyrighted/trademarked names or hardcoded `http(s)://` URLs in `lib/`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
