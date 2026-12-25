# packages/corsair_core

- **Purpose**: Pure-Dart card catalog, `<count>x<cardId>` deck parser/validator, deterministic card battle rules engine, wire-safe hidden-info projector, replay runner, neutral starter pack, and solo bot.
- **Allowed deps**: `meta`, `realm_core` only (never Flutter, never `dart:io`, never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/corsair_core.dart` (`CardCatalog`, `CardPackManifest`, `CardDefinition`, `CardAbility`, `DeckList`, `parseDeckListText`, `formatDeckListText`, `validateDeck`, `GameState`, `GameAction`, `GameEngine`, `projectGameState`, `ProjectedGameState`, `ReplayRecord`, `replayToStep`, `buildStarterPackManifest`, `buildStarterCatalog`, `buildStarterDeck`, `SoloBot`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_core`.
- **Invariants**: Pure deterministic reducer (no wall clock, no unseeded RNG); zero copyrighted/trademarked franchise names, images, or hardcoded `http(s)://` URLs; assign instance IDs only *after* shuffling and emit opaque positional IDs for face-down Life slots so `projectGameState` never leaks opponent hand, face-down Life, deck order, `rngState`, or opponent prompt secrets; `imageBaseUrl` requires `https` (or `http` loopback) with non-empty host and `imageUriFor` enforces base-path prefix; total Energy per seat is always conserved at 10; all encoders emit `Energy` names only (never legacy `Don` tokens), while `fromJson`/`fromName` decoders continue accepting legacy wire names for stored replays.
- **Tier**: at least Tier 2 (Tier 3 for shared domain/rules changes); run `./scripts/changes.py`.
