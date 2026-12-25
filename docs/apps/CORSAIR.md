# Corsair Architecture

*Status: Accepted direction (2026-12-25).*

**Corsair** is Realm's standalone, white-label, self-hosted online card battle simulator, built on the shared app-neutral Realm platform (`realm_core`, `realm_protocol`, `realm_client`, `realm_ui`, `realm_auth`, `realm_server_kit`). It pairs a pure-Dart deterministic rules engine (`corsair_core`) with a Relic 2 authoritative backend (`corsair_server`) and a responsive Flutter Web client (`corsair`) that runs solo matches offline out of the box.

## Zero-IP & Brand-Agnostic Rule

- **Zero copyrighted or trademarked assets**: No code, tests, docs, comments, or bundled packs may contain franchise names, copyrighted card codes, artwork, or trademarked resource terminology.
- **Neutral defaults**: Built-in cards use the `EX01-*` starter set (`Corsair Horizons Starter Set`), default branding is neutral `Corsair` (overridable via `AppBranding`), and the primary turn resource is **Energy** (runtime-configurable via `CORSAIR_RESOURCE_LABEL` / `CardPackManifest.resourceLabel`).
- **Operator-supplied card packs**: External catalog manifests enter only through runtime configuration (`CORSAIR_CARD_PACK_URL`) or local JSON import. `imageBaseUrl` requires `https` (or `http` loopback) with a non-empty host, and `imageUriFor` enforces the base-path prefix; missing or failing artwork falls back automatically to geometric emblem card frames.
- **No code generation or hardcoded URLs**: Plain Dart 3.14 primary constructors, sealed classes, and manual `fromJson`/`toJson`. Zero hardcoded `http(s)://` or `ws(s)://` URLs in `lib/`.

## Packages & Apps

Feature packages (`corsair_auth_ui`, `corsair_catalog`, `corsair_decks`, `corsair_lobby`, `corsair_table`) never import sibling `corsair_<feature>` packages; none of `packages/corsair_*` or `apps/corsair*` may import `tavern_*` or `grimoire_*`.

| Package / App | Role | Allowed Dependencies |
| :--- | :--- | :--- |
| `packages/corsair_core` | Pure-Dart card catalog, `<count>x<cardId>` deck parser/validator, deterministic rules engine, hidden-info projector, replay runner, neutral starter pack, and `SoloBot` | `meta`, `realm_core` only (no Flutter, no `dart:io`) |
| `packages/corsair_protocol` | Pure-Dart wire DTOs, typed `Endpoint` constants, and match WebSocket message contracts | `corsair_core`, `meta`, `realm_core`, `realm_protocol` only (no Flutter, no `dart:io`) |
| `packages/corsair_auth_ui` | Sign-in, self-registration (gated by `RegistrationMode.open`), and player profile UI (`PlayerAuthCubit`) | `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_catalog` | Card pack loader, search/filter (`CatalogCubit`), geometric card frames, and inspector widgets | `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_decks` | Deck builder, text decklist import/export, live legality validation (`DeckBuilderCubit`), and `LocalDeckRepository` | `corsair_core`, `corsair_protocol`, `flutter`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_lobby` | Public rooms, private room codes, Casual/Ranked matchmaking queue, and replay browser (`LobbyCubit`) | `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui` |
| `packages/corsair_table` | Responsive playmat for solo bot, goldfish, online match, and replay modes (`TableCubit`, `WebSocketMatchRepository`) | `corsair_core`, `corsair_protocol`, `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `web_socket` |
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
- **Board Limits & Keywords**: Up to `maxCharactersInPlay` (5) Characters per board; playing a 6th requires `trashCharacterInstanceId` on `PlayCardAction`. Supported `CardKeyword` values are `rush`, `blocker`, `doubleAttack`, and `banish`.
- **Interactive Prompts (`PendingPrompt`)**: Normal phase actions pause while a sealed prompt is pending (`ChooseTurnOrderPrompt`, `MulliganPrompt`, `SelectTargetsPrompt`, `SelectFromRevealedPrompt`, `LifeTriggerPrompt`). `PromptContinuation` resumes combat or end-of-turn steps automatically once resolved.
- **Battle Steps (`BattleStep`)**: During `TurnPhase.main`, `DeclareAttackAction` opens a battle moving through `attack` → `block` (`DeclareBlockerAction`) → `counter` (`PlayCounterCardAction` / `PassCounterStepAction`) → `damage`. Damage succeeds when attacker effective power ≥ defender effective power: Characters are K.O.'d; Leaders lose Life (`1` hit, or `2` with `doubleAttack`), and a hit at `0` Life ends the match (`EndReason.zeroLifeDamage`).
- **Life & Triggers**: By default, each lost Life card presents a `LifeTriggerPrompt` allowing the defender to either add the card to hand or activate its `[Trigger]` (`ResolveLifeTriggerAction`), which trashes the Life card and resolves its `AbilityTrigger.lifeTrigger` effects. Attackers with `banish` send the lost Life card directly to Trash without a trigger window.
- **Ability AST (`ability.dart`)**: Cards carry declarative, JSON-serializable `CardAbility` entries rather than embedded scripts:
  - Triggers (`AbilityTrigger`): `onPlay`, `whenAttacking`, `onBlock`, `onKO`, `activateMain`, `counter`, `lifeTrigger`, `endOfTurn`, `yourTurnAura`.
  - Costs (`AbilityCost`): `RestEnergyCost`, `RestSelfCost`, `TrashFromHandCost`, `ReturnEnergyCost`, `TrashSelfCost`, `TakeLifeCost`.
  - Effects (`EffectStep`): `DrawCardsEffect`, `ModifyPowerEffect`, `ModifyCostEffect`, `KoTargetEffect`, `BounceToHandEffect`, `BottomDeckEffect`, `RestTargetEffect`, `SetActiveEffect`, `AddEnergyEffect`, `AttachRestedEnergyEffect`, `SearchTopDeckEffect`, `TrashTopLifeEffect`, `RecoverLifeFromDeckEffect`.
  - Abilities may also declare `energyRequired`, `oncePerTurn`, and `optional`. Encoders emit only canonical Energy names; decoders remain backward-compatible with legacy wire names stored in existing JSON replays.
- **Determinism & RNG (`SeededRng`)**: Immutable 32-bit `xorshift32` PRNG safe across Dart VM and Web JS. Every shuffle returns `(result, nextRng)` and persists `rngState` inside `GameState`. Card instance IDs are assigned only *after* shuffling so sequential IDs never reveal deck order.
- **Hidden-Info Projection (`projectGameState`)**: Converts authoritative `GameState` into a wire-safe `ProjectedGameState` per `ViewerRole` (`p1`, `p2`, `spectator`).
  - Opponent hands (`visibleHand: null`), Main Deck order (`deckCount` only), and `rngState` are never serialized.
  - Face-down Life slots omit `cardId` even for their owner and expose opaque positional IDs (`<seat>_life_<i>`).
  - Private prompts (`SelectFromRevealedPrompt`, `LifeTriggerPrompt`) are redacted to `WaitingOnOpponentPrompt` for all non-owning viewers.
- **Replays (`ReplayRecord`, `replayToStep`)**: Stores `matchId`, `packVersion`, initial `seed`, both `DeckList`s, and the ordered `ReplayActionEntry` list. `replayToStep(catalog, record, stepCount)` deterministically reconstructs any turn state without mutating server data.
- **End Reasons (`EndReason`)**: `zeroLifeDamage`, `deckOut`, `concede`, `disconnectForfeit`.

## 2. Server Architecture (`corsair_server`)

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

## 3. Offline Fallback (`apps/corsair`)

`CorsairDependencies.live` wraps remote repositories with automatic degradation so the web app works without a running backend or active sign-in:

- **`OfflineFallbackAuthRepository`**: Returns `RegistrationMode.inviteOnly` and a `null` session when the server is unreachable (`networkError`, `serviceUnavailable`, `notFound`, `internalError`).
- **`OfflineFallbackDeckRepository`**: Serves `LocalDeckRepository` (pre-seeded with 6 legal starter decks from `buildStarterDeck`) when signed out, unauthorized, or offline.
- **`OfflineFallbackLobbyRepository`**: Tracks `CorsairSessionStatus` so live lobby WebSockets open only while signed in; returns empty room/replay lists offline and requires sign-in for online multiplayer mutations.
- **Solo Play**: `SoloBot` runs directly in the browser against `GameEngine` so quick solo and goldfish matches require no server round-trip.

## 4. Deployment

See [Deploying Corsair](../../deploy/corsair/README.md) for the single-server Docker Compose stack (`caddy`, `corsair_server`, Postgres 16, daily backups), `init.sh` secret generation, `CORSAIR_CARD_PACK_URL` + CSP `img-src` guidance, upgrades, and restore instructions. Everything under `deploy/` is Tier 4.

## 5. Testing & Verification

- **Deterministic gate**: `./scripts/check.sh --quiet --changed` (or target one package, e.g., `./scripts/check.sh --quiet packages/corsair_core`).
- **Package & app tests**: `(cd apps/corsair_server && dart test --reporter=failures-only)` and `(cd apps/corsair && flutter test --no-pub --reporter=failures-only)`.
- **Web build**: `(cd apps/corsair && flutter build web --no-pub)`.
- **Browser end-to-end flows**: `node scripts/run_flows.mjs corsair` runs `apps/corsair/flows.json` in headless Chrome against a live `corsair_server` instance.
