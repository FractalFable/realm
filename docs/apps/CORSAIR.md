# Corsair Architecture

*Status: Accepted direction (2026-12-25).*

**Corsair** is Realm's standalone, white-label, self-hosted online card battle simulator, built on the shared app-neutral Realm platform (`realm_core`, `realm_protocol`, `realm_client`, `realm_ui`, `realm_auth`, `realm_server_kit`). It pairs a pure-Dart deterministic rules engine (`corsair_core`) with a Relic 2 authoritative backend (`corsair_server`) and a responsive Flutter Web client (`corsair`) that runs solo matches offline out of the box.

## Zero-IP & Brand-Agnostic Rule

- **Zero copyrighted or trademarked assets**: No code, tests, docs, comments, or bundled packs may contain franchise names, copyrighted card codes, artwork, or trademarked resource terminology.
- **Neutral defaults**: Built-in cards ship as two neutral packs merged by default via `buildDefaultCorsairCatalog()`: the `EX01-*` starter set (`Corsair Horizons Starter Set`) and the 40-card `EX02-*` **Tidebreak Expansion** (`ex02-tides`, `buildEx02PackManifest`, `buildEx02StarterDeck`). Default branding is neutral `Corsair` (overridable via `AppBranding`), and the primary turn resource is **Energy** (runtime-configurable via `CORSAIR_RESOURCE_LABEL` / `CardPackManifest.resourceLabel`).
- **Operator-supplied card packs**: External catalog manifests enter only through runtime configuration (`CORSAIR_CARD_PACK_URL`) or local JSON import. `imageBaseUrl` requires `https` (or `http` loopback) with a non-empty host, and `imageUriFor` enforces the base-path prefix; missing or failing artwork falls back automatically to geometric emblem card frames.
- **No code generation or hardcoded URLs**: Plain Dart 3.14 primary constructors, sealed classes, and manual `fromJson`/`toJson`. Zero hardcoded `http(s)://` or `ws(s)://` URLs in `lib/`.

## Packages & Apps

Feature packages (`corsair_auth_ui`, `corsair_catalog`, `corsair_decks`, `corsair_lobby`, `corsair_table`) never import sibling `corsair_<feature>` packages; none of `packages/corsair_*` or `apps/corsair*` may import `tavern_*` or `grimoire_*`.

| Package / App | Role | Allowed Dependencies |
| :--- | :--- | :--- |
| `packages/corsair_core` | Pure-Dart multi-pack card catalog, game formats, `<count>x<cardId>` deck parser/validator, deterministic rules engine, hidden-info projector, replay runner, `EX01` starter pack, `EX02` Tidebreak pack, and `SoloBot` | `meta`, `realm_core` only (no Flutter, no `dart:io`) |
| `packages/corsair_protocol` | Pure-Dart wire DTOs, typed `Endpoint` constants, and match WebSocket message contracts | `corsair_core`, `meta`, `realm_core`, `realm_protocol` only (no Flutter, no `dart:io`) |
| `packages/corsair_auth_ui` | Sign-in, self-registration (gated by `RegistrationMode.open`), and player profile UI (`PlayerAuthCubit`) | `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_catalog` | Card pack loader, search/filter (`CatalogCubit`), geometric card frames, and inspector widgets | `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_decks` | Deck builder, `<count>x<cardId>` and `CSR1.` share-code import/export, deck stats (`DeckStatsPanel`), format picker with legality badges, live validation (`DeckBuilderCubit`), and `LocalDeckRepository` | `corsair_core`, `corsair_protocol`, `flutter`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_lobby` | Public rooms, private room codes, Casual/Ranked matchmaking queue, and replay browser (`LobbyCubit`) | `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_table` | Responsive playmat with mobile layout, turn-grouped `ActionLogSheet`, prompt banners + `TableLegalHints`, drag-and-drop with tap fallbacks, animations, and solo/goldfish/online/replay modes (`TableCubit`, `WebSocketMatchRepository`) | `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `web_socket` |
| `apps/corsair` | Thin responsive Flutter Web shell (`CorsairApp`, `CorsairDependencies`, `go_router` tabs, offline fallback wrappers) | All `corsair_*` packages, `flutter_bloc`, `go_router`, `material_ui`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` (no `dart:io`) |
| `apps/corsair_server` | Relic 2 authoritative backend, Postgres persistence, matchmaking, match WebSocket hub, and replay API | `corsair_core`, `corsair_protocol`, `meta`, `postgres`, `realm_auth`, `realm_core`, `realm_protocol`, `realm_server_kit`, `relic`, `web_socket` (no Flutter) |

## 1. Engine Model (`corsair_core`)

`GameEngine` is a pure, immutable reducer shared identically by the server and the offline client. `applyAction(state, actor, action)` returns an `EngineResult<GameState>` (`EngineOk` or `EngineErr(RuleError)`) without throwing or reading wall-clock time.

- **Turn & Match Phases (`TurnPhase`)**: `chooseTurnOrder`, `mulligan`, `refresh`, `draw`, `energy`, `main`, `end`, `gameOver`.
  - Setup deals an `openingHandSize` of 5 cards per seat with a single keep-or-redraw mulligan prompt (`MulliganPrompt`).
  - On Turn 1, the first player skips the Draw Phase and receives `+1` Energy; every subsequent turn refreshes rested cards, detaches attached Energy back to the Cost Area, expires `untilStartOfNextTurn` modifiers for the active seat, draws 1 card, and adds `+2` Energy (capped by remaining `energyDeck`).
- **Energy Economy**: Each seat has an Energy pool conserved at `energyDeckSize` (10) total across `activeEnergy`, `restedEnergy`, `energyDeck`, and `attachedEnergy` on the Leader and Characters (`PlayerBoardState.totalEnergy`).
  - Active Energy pays card and ability costs or attaches via `AttachEnergyAction` (`attachEnergy`, granting `+1000` power during the owner's turn).
  - Ability costs use `RestEnergyCost` (`restEnergy`) and `ReturnEnergyCost` (`returnEnergy`), while effects use `AddEnergyEffect` (`addEnergy`) and `AttachRestedEnergyEffect` (`attachRestedEnergy`).
  - Insufficient resources return `RuleErrorCode.insufficientEnergy`.
- **Board Limits & Keywords**: Up to `maxCharactersInPlay` (5) Characters per board; playing a 6th requires `trashCharacterInstanceId` on `PlayCardAction`. Supported `CardKeyword` values are `rush`, `blocker`, `doubleAttack`, `banish`, `evasive` (cannot be blocked), and `steadfast` (immune to effect-based K.O., only K.O.'d in battle). Temporary keyword grants are tracked via `KeywordModifier` (`{targetInstanceId, keyword, duration, sourceSeat}`) and expired by `ModifierDuration` (`thisBattle`, `thisTurn`, `untilStartOfNextTurn`).
- **Interactive Prompts (`PendingPrompt`)**: Normal phase actions pause while a sealed prompt is pending (`ChooseTurnOrderPrompt`, `MulliganPrompt`, `SelectTargetsPrompt`, `SelectFromRevealedPrompt`, `LifeTriggerPrompt`). `PromptContinuation` resumes combat, trigger draining, or end-of-turn steps automatically once resolved.
- **Deterministic Trigger Queue (`PendingTrigger`)**: When several abilities trigger simultaneously (`onKO`, `whenAttacking`, `onBlock`, `endOfTurn`, `yourTurnAura`, `onPlay`, `lifeTrigger`), they enter `GameState.pendingTriggers` ordered turn player first, then by board position. Each trigger resolves completely—pausing on prompts via `pendingPrompt` and re-checking `conditions` plus `energyRequired`/in-play validity for board-bound triggers—before the next starts. Non-`onKO`/`lifeTrigger`/`onPlay` triggers whose source left play or lost required Energy are skipped.
- **Battle Steps (`BattleStep`)**: During `TurnPhase.main`, `DeclareAttackAction` opens a battle moving through `attack` → `block` (`DeclareBlockerAction`, bypassed by `evasive`) → `counter` (`PlayCounterCardAction` / `PassCounterStepAction`) → `damage`. Damage succeeds when attacker effective power ≥ defender effective power: Characters are K.O.'d (battle K.O. bypasses `steadfast`); Leaders lose Life (`1` hit, or `2` with `doubleAttack`), and a hit at `0` Life ends the match (`EndReason.zeroLifeDamage`).
- **Life & Triggers**: By default, each lost Life card presents a `LifeTriggerPrompt` allowing the defender to either add the card to hand or activate its `[Trigger]` (`ResolveLifeTriggerAction`), which trashes the Life card and resolves its `AbilityTrigger.lifeTrigger` effects. Attackers with `banish` send the lost Life card directly to Trash without a trigger window.
- **Ability AST (`ability.dart`)**: Cards carry declarative, JSON-serializable `CardAbility` entries rather than embedded scripts:
  - Triggers (`AbilityTrigger`): `onPlay`, `whenAttacking`, `onBlock`, `onKO`, `activateMain`, `counter`, `lifeTrigger`, `endOfTurn`, `yourTurnAura`.
  - Conditions (`AbilityCondition`): `lifeAtMost` (`count`), `handAtMost` (`count`), `controlsTrait` (`trait`, optional `minCount`), and `opponentCharactersAtLeast` (`count`). Checked at trigger/activation time and re-checked when drained from `pendingTriggers`.
  - Costs (`AbilityCost`): `RestEnergyCost`, `RestSelfCost`, `TrashFromHandCost`, `ReturnEnergyCost`, `TrashSelfCost`, `TakeLifeCost`.
  - Effects (`EffectStep`): `DrawCardsEffect`, `ModifyPowerEffect`, `ModifyCostEffect`, `KoTargetEffect`, `BounceToHandEffect`, `BottomDeckEffect`, `RestTargetEffect`, `SetActiveEffect`, `AddEnergyEffect`, `AttachRestedEnergyEffect`, `SearchTopDeckEffect`, `TrashTopLifeEffect`, `RecoverLifeFromDeckEffect`, `koAll` (filtered board wipe respecting `steadfast` and queuing `onKO`), `grantKeyword` (with `ModifierDuration`), `returnFromTrash` (filtered return to hand), `playFromTrash` (Character filtered by `maxCost`/trait/color), and `drawThenTrash` (draw N then prompt to trash M; deck-out stops before the prompt).
  - Abilities may also declare `energyRequired`, `oncePerTurn`, `conditions`, and `optional`. Encoders emit only canonical Energy names; decoders remain backward-compatible with legacy wire names stored in existing JSON replays.
- **Structured Timeline Log (`GameLogEntry`)**: Log entries retain `type` and `message` for compatibility and add optional `kind` (`matchLifecycle`, `turn`, `energy`, `play`, `ability`, `attack`, `block`, `counter`, `battle`, `ko`, `damage`, `life`, `search`), `sourceInstanceId`, and `targetInstanceIds` for UI timeline grouping and icons. Decoding is lenient for older logs.
- **Determinism & RNG (`SeededRng`)**: Immutable 32-bit `xorshift32` PRNG safe across Dart VM and Web JS. Every shuffle returns `(result, nextRng)` and persists `rngState` inside `GameState`. Card instance IDs are assigned only *after* shuffling so sequential IDs never reveal deck order.
- **Hidden-Info Projection (`projectGameState`)**: Converts authoritative `GameState` into a wire-safe `ProjectedGameState` per `ViewerRole` (`p1`, `p2`, `spectator`).
  - Opponent hands (`visibleHand: null`), Main Deck order (`deckCount` only), and `rngState` are never serialized.
  - Face-down Life slots omit `cardId` even for their owner and expose opaque positional IDs (`<seat>_life_<i>`).
  - Private prompts (`SelectFromRevealedPrompt`, `LifeTriggerPrompt`, and `drawThenTrash` `SelectTargetsPrompt`) are redacted to `WaitingOnOpponentPrompt` for all non-owning viewers.
  - `ProjectedGameState.pendingTriggers` (`ProjectedPendingTrigger`) redacts hidden-zone sources (`sourceInstanceId`/`sourceCardId` omitted, `abilityId: "hidden"`). `keywordModifiers` is emitted only when non-empty.
- **Replays (`ReplayRecord`, `replayToStep`)**: Stores `matchId`, `packVersion`, initial `seed`, both `DeckList`s, and the ordered `ReplayActionEntry` list. `replayToStep(catalog, record, stepCount)` deterministically reconstructs any turn state without mutating server data.
- **End Reasons (`EndReason`)**: `zeroLifeDamage`, `deckOut`, `concede`, `disconnectForfeit`.
- **`SoloBot`**: Deterministic heuristic AI over `GameEngine.legalActions`, extended to value `evasive`, `steadfast`, and the five new effect steps (including trash/hand target prompts).

## 2. Packs, Formats & Deck Tools

- **Multi-Pack Catalog (`CardCatalog.merge`)**: Merges multiple `CardPackManifest`s into one catalog. Empty lists and duplicate card IDs (intra-pack or cross-pack) throw errors; per-pack `imageBaseUrl` isolation and `packIdFor` are preserved. `buildDefaultCorsairCatalog()` merges `EX01` (`starterPackId`) and `EX02` (`ex02PackId = 'ex02-tides'`, 40 neutral cards + `buildEx02StarterDeck()`) and is wired into both the offline/live client and `corsair_server`. `buildStarterCatalog()` remains unchanged for starter-only tests.
- **Game Formats (`GameFormat`)**: Packs may declare formats (`id`, `name`, allowed `packIds`, `bannedBaseIds`, `restrictedBaseIds`), including `standard` (`EX01` + `EX02`) and `ex02-only` (`EX02 Block`). `GameFormat.fromJson` validates restrictions strictly. `validateDeck(deck, catalog, {GameFormat? format})` adds `DeckIssueCode.cardNotInFormat` and `DeckIssueCode.restrictedExceeded` (emitted only when the format cap is the binding limit). Server deck validation continues using the default format with no DB migration.
- **Deck Builder Tools (`corsair_decks`)**:
  - **Stats (`DeckStatsPanel` / `computeDeckStats`)**: Color, type, and counter-value distributions plus trigger count alongside `DeckCostCurveChart`.
  - **Versioned Share Codes (`deckShareCodePrefix = 'CSR1.'`)**: Compact unpadded base64url decklist codes imported alongside `<count>x<cardId>` text (stripping whitespace inside payloads while rejecting malformed/wrong-version codes).
  - **Format Picker & Legality Badges**: Switch active formats live in the deck builder, showing per-deck legality badges and format-aware copy limits.

## 3. Server Architecture (`corsair_server`)

`apps/corsair_server` is a Relic 2 backend using PostgreSQL 16 with numbered migrations (`0001_player_profiles.sql` through `0004_matches_and_replays.sql` defining `player_profiles`, `decks`, `rooms`, `matchmaking_queue`, `matches`, and `match_actions`), `Sql.named` bound parameters only, and `realm_auth` session cookies (`HttpOnly`, `Secure`, `SameSite=Strict`).

- **Configuration**: `CorsairServerConfig` reads `HOST`, `PORT`, `DATABASE_URL` / `DATABASE_URL_FILE`, `MIGRATIONS_DIR`, `AUTH_MIGRATIONS_DIR`, `PUBLIC_URL`, `TRUST_PROXY`, `CORSAIR_REGISTRATION_MODE` (`open` | `inviteOnly`), `CORSAIR_CARD_PACK_URL`, and `CORSAIR_RESOURCE_LABEL` (default `Energy`).
- **REST Endpoints**:
  - Public & platform: `/api/v1/corsair/config`, `/api/v1/bootstrap`, `/api/v1/health`, plus `realm_auth` routes.
  - Players: `POST /api/v1/players/register`, `GET` / `PATCH /api/v1/players/me`.
  - Decks (server-side `validateDeck`, owner-scoped mutations): `GET` / `POST /api/v1/decks`, `POST /api/v1/decks/delete`.
  - Rooms: `GET` / `POST /api/v1/rooms`, `POST /api/v1/rooms/join`, `POST /api/v1/rooms/leave`.
  - Matchmaking: `POST /api/v1/matchmaking/enqueue`, `POST /api/v1/matchmaking/cancel`, `GET /api/v1/matchmaking/status`.
  - Replays (`getReplay` refuses active matches with `403`): `GET /api/v1/replays`, `POST /api/v1/replays/get`.
- **Matchmaking Locks**: Pairing runs inside a transaction holding `pg_advisory_xact_lock(hashtext('corsair_mm:' || @mode))` so concurrent requests for the same mode never double-pair. `cancel` guards with `matched_match_id IS NULL`.
- **Live Lobby Socket (`/api/v1/ws`)**: Streams lightweight refresh hints (`CorsairLiveEvents.roomsChanged`, `CorsairLiveEvents.matchmakingUpdated`) via `realm_server_kit`'s `LiveHub`; clients always refetch authoritative state over REST.
- **`MatchSocketHub` (`/api/v1/matches/:matchId/ws`)**:
  - Enforces `isSameOrigin`, authenticates via `SessionAuthenticator.anyone`, and checks `allowSpectators`.
  - `MatchService.loadMatch` coalesces concurrent loads, serializes mutations per match through `ActiveMatch.runSerialized`, enforces `expectedSequence` idempotency, and evicts finished matches from memory.
  - Broadcasts each `MatchSnapshotMessage` projected individually via `projectGameState(state, viewer)`. Spectators cannot submit actions.
- **Disconnect Grace**: When a seated player loses their last socket while a match is active, `MatchSocketHub` broadcasts `MatchPresenceMessage` with `reconnectDeadlineMs` and starts a grace timer (default `90s`, configurable via constructor). Reconnecting cancels the timer and resumes; expiration invokes `MatchService.forfeitDisconnected`, ends the match as `EndReason.disconnectForfeit`, cancels remaining timers, and broadcasts the final snapshot.

## 4. Playmat UX & Offline Fallback (`corsair_table`, `apps/corsair`)

- **Responsive Playmat (`corsair_table`)**:
  - Below `600px` wide: stacked mobile layout with a collapsible opponent zone (`corsair_toggle_opponent_board`) and toggleable bottom hand sheet (`corsair_hand_sheet_toggle`).
  - Turn-grouped, auto-scrolling **`ActionLogSheet`** (`showActionLogSheet`, `showCombatLogSheet` alias) with `ActionLogFilter` (`all`, `mine`, `opponent`), rendering structured `GameLogEntry.kind` labels/icons with fallback to `type`/`message`.
  - **Prompt Banners & Legal Highlights**: All prompt banners display step title, instructions, and chosen-vs-required target counts. `TableLegalHints` highlights legal sources and targets computed from `GameEngine.legalActions` (falling back to projected state online).
  - **Drag-and-Drop with Tap Fallbacks**: `Draggable<TableDragPayload>` / `DragTarget<TableDragPayload>` support dragging hand cards to play, Energy to attach to Leader/Character, and active attackers to opponent targets. Every drag keeps its accessible tap path.
  - **Animations**: `AnimatedRotation` for rest/active, `AnimatedSwitcher` for cards entering/leaving slots, and life/damage flash—all gated by `MediaQuery.disableAnimationsOf(context)`.
- **Offline Fallback (`apps/corsair`)**: `CorsairDependencies.live` wraps remote repositories so the web app works without a running backend or active sign-in:
  - **`OfflineFallbackAuthRepository`**: Returns `RegistrationMode.inviteOnly` and a `null` session when the server is unreachable (`networkError`, `serviceUnavailable`, `notFound`, `internalError`).
  - **`OfflineFallbackDeckRepository`**: Serves `LocalDeckRepository` (pre-seeded with 6 legal `EX01` starter decks from `buildStarterDeck`) when signed out, unauthorized, or offline.
  - **`OfflineFallbackLobbyRepository`**: Tracks `CorsairSessionStatus` so live lobby WebSockets open only while signed in; returns empty room/replay lists offline and requires sign-in for online multiplayer mutations.
  - **Solo Play**: `SoloBot` runs directly in the browser against `GameEngine` so quick solo and goldfish matches require no server round-trip.

## 5. Deployment

See [Deploying Corsair](../../deploy/corsair/README.md) for the single-server Docker Compose stack (`caddy`, `corsair_server`, Postgres 16, daily backups), `init.sh` secret generation, `CORSAIR_CARD_PACK_URL` + CSP `img-src` guidance, upgrades, and restore instructions. Everything under `deploy/` is Tier 4.

## 6. Testing & Verification

- **Deterministic gate**: `./scripts/check.sh --quiet --changed` (or target one package, e.g., `./scripts/check.sh --quiet packages/corsair_core`).
- **Package & app tests**: `(cd apps/corsair_server && dart test --reporter=failures-only)` and `(cd apps/corsair && flutter test --no-pub --reporter=failures-only)`.
- **WebSocket load test**: `apps/corsair_server/test/match_socket_load_test.dart` runs 20 concurrent matches (2 seats + 1 spectator each, 60 live WebSockets) driven by `SoloBot` against `TestPostgres`, asserting exact `projectGameState` parity, zero hidden-info leaks, monotonic sequences, idempotent duplicate `expectedSequence` rejection, mid-game disconnect/reconnect resume, and short-grace forfeit.
- **Web build**: `(cd apps/corsair && flutter build web --no-pub)`.
- **Browser end-to-end flows**: `node scripts/run_flows.mjs corsair` runs all 10 flows in `apps/corsair/flows.json` (`open_lobby`, `browse_decks`, `import_decklist`, `browse_catalog`, `start_solo_bot`, `action_log_and_mobile_layout`, `prompt_banner_steps`, `solo_bot_mulligan`, `deck_stats_and_formats`, `deck_share_code`) in headless Chrome against a live `corsair_server` instance.
