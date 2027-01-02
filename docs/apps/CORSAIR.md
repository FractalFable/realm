# Corsair Architecture

*Status: Accepted direction (2026-12-25).*

**Corsair** is Realm's standalone, white-label, self-hosted online card battle simulator, built on the shared app-neutral Realm platform (`realm_core`, `realm_protocol`, `realm_client`, `realm_ui`, `realm_auth`, `realm_server_kit`). It pairs a pure-Dart deterministic rules engine (`corsair_core`) with a Relic 2 authoritative backend (`corsair_server`) and a responsive Flutter client (`corsair`), for browsers and as an app for Windows and macOS, that runs solo matches offline out of the box.

## Notes by Topic

Read only the one for your task. A new note goes to its topic, never here.

| Topic | Read it for |
| :--- | :--- |
| [Engine](corsair/engine.md) | Turns, Energy, the board, prompts, battles, Life, the match log, hidden information, replays, and random numbers |
| [Effects](corsair/effects.md) | Triggers, conditions, costs, and effects of cards |
| [Rules file](CORSAIR_RULES.md) | Rules and words that a card pack can change |
| [Bots & Simulator](corsair/bots.md) | The bots, their levels and styles, the statistics of a meta, and the deck helper |
| [Solo Modes](corsair/solo_modes.md) | Arena, Voyages, and the learning path |
| [Packs, Formats & Deck Tools](corsair/cards_and_decks.md) | The catalog, formats, the deck builder, backups, card lists, and decks from pictures |
| [Table](corsair/table.md) | The screen of a match: layout, choosing, dragging, reconnecting, and rematches |
| [Looks, Animations & Sounds](corsair/looks.md) | Playmats, sleeves, own pictures, what moves, and what sounds |
| [Replays, Review & Coach](corsair/replays.md) | Replays, watching, the review, the coach, checkpoints, and logs |
| [Lobby, Settings & Offline Play](corsair/lobby_and_offline.md) | The start page, rooms, the settings, and playing without a server |
| [Server](corsair/server.md) | Endpoints, accounts, matchmaking, and the live match |
| [Tournaments](corsair/tournaments.md) | Swiss rounds, the bracket, standings, and the time limit of a game |
| [Windows App](corsair/windows.md) | Running, building, and its differences from the browser |
| [macOS App](corsair/macos.md) | Running, building, and its differences from the Windows app |
| [Features](../../apps/corsair/features.md) | All that players can do, with gestures, keys, and settings. Each change adds to it |
| [Testing](corsair/testing.md) | Tests, load tests, and flows |

## Zero-IP & Brand-Agnostic Rule

- **Zero copyrighted or trademarked assets**: No code, tests, docs, comments, or bundled packs may contain franchise names, copyrighted card codes, artwork, or trademarked resource terminology.
- **Checked automatically**: [`reserved_names.py`](../../scripts/reserved_names.py) refuses real names, card numbers, and pictures of unknown origin in files, commits, branch names, and PR texts. `ship.py` and a Git hook check before a push, `check.sh` and CI again. Cloud sessions turn the hook on; elsewhere, run `git config core.hooksPath .githooks` once (needs `python3`). It cannot see: common words that are also a character's name, a name of two common words in lowercase or across two lines, comments on GitHub, and screenshots in a PR, which must show only the built-in cards.
- **Neutral defaults**: Built-in cards ship as two neutral packs merged by default via `buildDefaultCorsairCatalog()`: the `EX01-*` starter set (`Corsair Horizons Starter Set`) and the 40-card `EX02-*` **Tidebreak Expansion** (`ex02-tides`, `buildEx02PackManifest`, `buildEx02StarterDeck`). Default branding is neutral `Corsair`; `CORSAIR_NAME` and `CORSAIR_COLOR` change it, the web app loads them before `runApp` (`loadServerBranding`), and `GET /api/v1/manifest.json` gives the name to home screens, and the primary turn resource is **Energy** (runtime-configurable via `CORSAIR_RESOURCE_LABEL` / `CardPackManifest.resourceLabel`).
- **Operator-supplied card packs**: External catalog manifests enter only through runtime configuration (`CORSAIR_CARD_PACK_URL`) or local JSON import. `corsair_server` reads the configured pack once at startup (`loadCardPack`), refuses to start if it is unusable, merges it with the built-in packs (or, if the pack has `rules` or `replacesBuiltIn`, uses only that pack; see [Corsair Rules File](CORSAIR_RULES.md#in-a-card-pack)), and serves it at `GET /api/v1/corsair/card-pack`. Only signed-in players get it (without a pack, or without a database, everyone does), and only they get the files in `branding/`: the proxy asks `checkBrandingAccess` for each, and serves them below `/api/`, the only path that gets the session cookie. No public answer may name the pack, its address, or its cards. The web app loads the pack before `runApp` (`ServerCards.load`). If the server refuses, `CorsairStart` shows the sign-in page first, and again after signing out. `CorsairDatabase.adaptToCards` then ends active matches that the current cards cannot continue, and drops queue entries and waiting rooms with illegal decks. A page that lacks a card of an online match asks for a reload. `imageBaseUrl` requires `https` (or `http` loopback) with a non-empty host, and `imageUriFor` enforces the base-path prefix; `energyImagePath` names a picture of Energy below it, which players can choose as the sign for it (`EnergyPictureScope`); `powers` gives the names of cards a power for their animations (`{"Example Captain": "fire"}`, the names of `Power`); missing or failing artwork falls back automatically to geometric emblem card frames, and one that failed is asked for again for up to two minutes (`CorsairCardArt`), because a server that restarts gives none. A card with `"unfinished": true` leaves out something that it says: the table names it to the players when it is played, or at the start of the match if it is a Leader.
- **No code generation or hardcoded URLs**: Plain Dart 3.14 primary constructors, sealed classes, and manual `fromJson`/`toJson`. Zero hardcoded `http(s)://` or `ws(s)://` URLs in `lib/`.

## Naming a Card

Different cards often have the same name. Wherever text names a card (lists, prompts, messages, the log, copied text, screen reader labels), use `CardDefinition.nameWithId`, such as `Deckhand (EX01-003)`, unless the number stands right next to the name. The small cards on the table have no room for it: their preview and their screen reader label have it. People can select and copy such lists (`RealmSelectionArea`).

## Packages & Apps

Feature packages (`corsair_arena`, `corsair_auth_ui`, `corsair_backup`, `corsair_catalog`, `corsair_decks`, `corsair_learning`, `corsair_lists`, `corsair_lobby`, `corsair_meta`, `corsair_music`, `corsair_results`, `corsair_review`, `corsair_scan`, `corsair_table`, `corsair_tournaments`, `corsair_training`, `corsair_voyage`) never import sibling `corsair_<feature>` packages; none of `packages/corsair_*` or `apps/corsair*` may import `tavern_*` or `grimoire_*`. What two of them need goes into `corsair_art` (widgets), `corsair_looks` (what a player can choose the look of), or `corsair_core` (without Flutter). The `AGENTS.md` of each package says what it may depend on.

| Package / App | Role |
| :--- | :--- |
| `packages/corsair_core` | Pure-Dart multi-pack card catalog, game formats, `<count>x<cardId>` deck parser/validator, deterministic rules engine, hidden-info projector, replay runner, `EX01` starter pack, `EX02` Tidebreak pack, `SoloBot` (`BotDifficulty`), and the meta simulator |
| `packages/corsair_protocol` | Pure-Dart wire DTOs, typed `Endpoint` constants (including leaderboard, live matches, and active match rejoin), and match WebSocket message contracts (including `MatchEmote`) |
| `packages/corsair_art` | Draws what packs and Corsair describe: places (`paintShapes`), treasures (`TreasurePicture`), and the text of cards as on printed ones (`EffectText`, `TriggerText`). Also what several screens share: the colors of cards, cards without a picture (`CardFallbackArt`, `CardAsText`), panels with a heading, buttons with a name for tests (`NamedButton`), pictures from a file in a limited size (`openPicture`), the parts of a run, and `DeckHighlighter`, which dims the cards of a deck that a hovered cost or counter does not count. Not a feature, so any of them may use it |
| `packages/corsair_looks` | How it looks and moves for a player: own playmats, sleeves, attack arrows, card borders (a shield around blockers), particles, what cards do, and own pictures, with the choices (`PlayerLook`), who keeps them (`PlayerLooks`), and what draws them. Not a feature, so any of them may use it |
| `packages/corsair_arena` | Arena: a player drafts a deck and improves it from match to match, against bots or people (`ArenaScreen`, `ArenaCubit`, `ArenaStore`, `OnlineArenaScreen`, `OnlineArenaCubit`) |
| `packages/corsair_auth_ui` | Sign-in, self-registration (with an invite code while `RegistrationMode.inviteOnly`), and player profile UI (`PlayerAuthCubit`) |
| `packages/corsair_backup` | Saves what is on the device to a file and restores it: `showBackupDialog`, `BackupCubit`, `BackupPart` |
| `packages/corsair_catalog` | Card pack loader, multi-pack/keyword/trait search & filter (`CatalogCubit`, `isBuiltInCatalog`), geometric card frames, inspector widgets, and the card statistics (`StatisticsScreen`, `CardStatistics`: a new `EffectStep`, cost, condition, or trigger gets a kind and a label there) |
| `packages/corsair_decks` | Deck builder, `<count>x<cardId>` and `CSR1.` share-code import/export, deck stats (`DeckStatsPanel`), format picker with legality badges, `OpeningHandDialog` simulator, deck clone, pool filters, live validation (`DeckBuilderCubit`), and `LocalDeckRepository` (`EX01` + `EX02` starters) |
| `packages/corsair_learning` | Learning path for new players, step by step (`LearningScreen`, `LearningCubit`, `LearningStore`) |
| `packages/corsair_lists` | The cards a player owns, wants, and plans to buy: `CardListsScreen`, `CardCountsEditor` for a card, `showMissingCardsDialog` for a deck, `CardListsCubit`, and `SyncedCardListRepository` |
| `packages/corsair_lobby` | Public rooms, private room codes, Casual/Ranked matchmaking queue, leaderboard, live spectate list, active-match rejoin banner, replay browser (`LobbyCubit`), `SoloSetupDialog`, `WatchSetupDialog`, and `BothSidesSetupDialog` |
| `packages/corsair_meta` | Meta tab: choose decks and how common they are, matchup table, deck improvement, saving improved decks as new ones (`MetaCubit`, `MetaScreen`), the deck helper (`DeckHelperCubit`, `DeckHelperScreen`), and the web workers or isolates that play the matches |
| `packages/corsair_music` | Background music: `MusicPlayer`, `MusicScope`, `showMusicDialog`, and the player's own songs |
| `packages/corsair_results` | The player's own win rates (`ResultsScreen`, `ResultsCubit`, `ResultRepository`) |
| `packages/corsair_review` | Review of a finished match in its replay (`MatchReviewPanel`, `MatchReviewCubit`). Also the threads of the coach (`openCoach`) and of the bot (`openBotThinker`) |
| `packages/corsair_scan` | Builds a deck from a picture: choose or paste it, compare what was read, and correct it (`showDeckScanDialog`, `CardPrintRepository`). Also compares orders with wants lists (`MarketScreen`). Has their threads (`StartScan`) |
| `packages/corsair_sync` | [Progress in the Account](corsair/lobby_and_offline.md#progress-in-the-account) (`AccountSync`, `SyncPart`). Not a feature |
| `packages/corsair_table` | Responsive playmat with a mobile layout, `ActionLogSheet`, prompts + `TableLegalHints`, pending trigger tray, keyboard shortcuts, drag-and-drop with tap fallbacks, animations, local replay recording & `1x`/`2x` auto-play, WS auto-reconnect & grace countdown, and reactions (`TableCubit`, `WebSocketMatchRepository`) |
| `packages/corsair_tournaments` | Tournaments between the players of a server or against bots: sign-up, pairings, standings, and the bracket (`TournamentsScreen`, `TournamentScreen`, `TournamentsCubit`, `BotTournamentCubit`) |
| `packages/corsair_training` | What cost the player the most, and those moments to play again (`TrainingScreen`, `MomentBar`) |
| `packages/corsair_vision` | Finds cards and lists in a picture, in plain Dart without a service (`DeckReader`, `CardPrints`) or on Cardmarket (`MarketReader`). Not a feature. See [Decks from Pictures](corsair/cards_and_decks.md#decks-from-pictures) |
| `packages/corsair_voyage` | Voyage, a solo mode in which a deck grows from fight to fight (`VoyageScreen`, `VoyageCubit`, `VoyageStore`) |
| `apps/corsair` | Thin responsive Flutter shell for browsers, Windows, and macOS (`CorsairApp`, `CorsairDependencies`, `go_router` tabs, offline fallback wrappers) |
| `apps/corsair_server` | Relic 2 authoritative backend, Postgres persistence, matchmaking, match WebSocket hub, and replay API |

## Patch Notes & Versions

A PR that players notice adds a file to `apps/corsair/patch_notes/`, such as `2027-01-31_dice.txt`, with today's date (UTC, and not older than the newest there) and a line for each thing: `New: ...`, `Better: ...`, or `Fixed: ...`. Write what players see, in their words, without names of code; `Energy` becomes the word of the card pack. Otherwise the PR says `Patch notes: none, <why>`, such as for a move of files or a part that nobody can reach yet; [`pr_gate.py`](../../scripts/pr_gate.py) asks for one of the two. The version follows from these files, such as `2027.1.31.2` after the second of that day ([`realm_patch_notes`](../../packages/realm_patch_notes/AGENTS.md)).

The same PR keeps the [list of features](../../apps/corsair/features.md) true: it adds what is new, with today's date and how to use it, and corrects or removes the rest. What does not show on the screen, such as a gesture or a key, goes into **Easy to Miss**, and a setting below **Settings** with its default. If a note says `New:` or `Better:` and the list needs no change, the PR says `Feature list: none, <why>`.

## Limits

[`check_hygiene.py`](../../scripts/check_hygiene.py) refuses what lets Corsair grow out of hand. Never raise a number to get a PR through.

- **Unused code**: a public name in `lib/` that nothing outside of tests uses. Remove it. What only tests need gets `@visibleForTesting`, and what a tool outside of this repository needs `// realm-allow-unused: <why>`. A file that a later PR is to use has `// realm-allow-unused-file: <why>` at its top until then.
- **Long files**: over 1,500 lines. Those that were longer before are in `LONG_FILES` with a number of their own. Move a topic into another file, in the packages with parts into a new part.
- **Long notes**: over 30 kB for one topic, or 15 kB for this page.

## Deployment

See [Deploying Corsair](../../deploy/corsair/README.md) for the single-server Docker Compose stack (`caddy`, `corsair_server`, Postgres 16, daily backups), `init.sh` secret generation, `CORSAIR_CARD_PACK_URL` + CSP `img-src` guidance, upgrades, and restore instructions. Everything under `deploy/` is Tier 4.
