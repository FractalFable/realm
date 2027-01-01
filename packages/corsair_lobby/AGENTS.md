# packages/corsair_lobby

- **Purpose**: Public rooms, private room codes, Casual/Ranked matchmaking queue, and replay browser for Corsair.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `flutter_bloc`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`. Never import any other `corsair_<feature>` package.
- **Public API**: `lib/corsair_lobby.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_lobby`.
- **Invariants**:
  - Live WebSocket signals on `/api/v1/ws` are refresh hints only (`CorsairLiveEvents.roomsChanged`, `CorsairLiveEvents.matchmakingUpdated`, `LiveConnected`); authoritative room, queue, and replay state is always refetched over typed `corsair_protocol` endpoints.
  - `LobbyCubit` cancels its `liveSignals()` subscription in `close()` and guards every `emit()` after async boundaries with `isClosed`.
  - Only server-validated decks (`SavedDeckDto.isValid == true`) may be selected for matchmaking or room creation/joining; when none are valid, actions stay disabled and the deck builder shortcut is offered.
  - Zero copyrighted/trademarked names or hardcoded `http(s)://` URLs in `lib/`.
  - After a dialog closes, look at the state of the cubit again before changing anything: a search or a request may have started meanwhile. Test that case.
  - A change of the look is tested from 320 px with text twice as large to full HD, in light and dark. Check what the change promises at each size, not only that it fits: a low window often takes another branch of the layout. Heights are measured at phone width with the letters of the app (`loadRealmFonts`).
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
- **Late answers**: `load()` runs at the start and again on sign-in, so a newer load drops an older one as a whole. A failed question never counts as the newest answer, and the offline repositories pass on an error where "nothing" would take something away from the player.
