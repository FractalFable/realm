# packages/corsair_table

- **Purpose**: Responsive interactive card battle playmat, solo bot, goldfish, online match, and replay UI.
- **Allowed deps**: `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `web`, `web_socket`. Do not import any other `corsair_<feature>` package.
- **Public API**: `lib/corsair_table.dart` exports:
  - `MatchSessionRepository`, `WebSocketMatchRepository`, `FakeMatchSessionRepository`
  - `LocalMatchStore`, `SavedLocalMatch`, `MatchLogStore`
  - `TableMode`, `TableState`, `TableIdle`, `TableConnecting`, `TableActive`, `TableError`, `ProjectedGameStateMetrics`
  - `TableCubit`
  - `GameSounds`, `SoundOutput`, `SoundScope`, `TableSound`, `showSoundDialog`
  - `GameTableScreen`, `ReplayReviewBuilder`, `BoardCardTile`, `CardBackTile`, `cardWidthFor`, `cardColorAccent`, `cardKeywordLabel`
  - `showCardInspectorDialog`, `showActionLogSheet`, `ActionLogSheet`, `ActionLogFilter`, `showReportProblemDialog`, `showPlayedMatchesDialog`, `markMoment`, `showTrashViewerDialog`, `confirmConcedeDialog`
- **Commands**: `dart format packages/corsair_table`, `dart analyze --fatal-infos packages/corsair_table`, `(cd packages/corsair_table && flutter test --reporter=failures-only)`.
- **Invariants**:
  - Zero copyrighted or trademarked franchise names, card codes, images, or resource names; always display the words of `catalog.words` (such as `energy`, `character`, `life`), and what `catalog.rules` allows.
  - Zero hardcoded `http(s)://` or `ws(s)://` URLs in `lib/`; `WebSocketMatchRepository` derives match socket URIs strictly from `ClientEndpointConfig.endpoint(matchWebSocketPath(matchId))`.
  - No code generation; keep `TableState` sealed and immutable, and keep playmat rendering self-contained from `CardDefinition` and `CardInstance` across light/dark `RealmTheme` and compact/expanded viewports.
  - What the device keeps of a match must survive a reload at any time: test it also before the first action, when `ReplayRecord.actions` is empty.
  - Replay mode never dispatches gameplay mutations and steps deterministically via `replayToStep`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
