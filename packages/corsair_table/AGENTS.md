# packages/corsair_table

- **Purpose**: Responsive interactive card battle playmat, solo bot, goldfish, online match, and replay UI.
- **Allowed deps**: `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `web`, `web_socket`. Do not import any other `corsair_<feature>` package.
- **Public API**: `lib/corsair_table.dart`.
- **Commands**: `dart format packages/corsair_table`, `dart analyze --fatal-infos packages/corsair_table`, `(cd packages/corsair_table && flutter test --reporter=failures-only)`.
- **Invariants**:
  - Zero copyrighted or trademarked franchise names, card codes, images, or resource names; always display the words of `catalog.words` (such as `energy`, `character`, `life`), and what `catalog.rules` allows. Only the pool of Energy and its small copy at the opponent are a picture instead, with the word in the tooltip and for screen readers.
  - Zero hardcoded `http(s)://` or `ws(s)://` URLs in `lib/`; `WebSocketMatchRepository` derives match socket URIs strictly from `ClientEndpointConfig.endpoint(matchWebSocketPath(matchId))`.
  - No code generation; keep `TableState` sealed and immutable, and keep playmat rendering self-contained from `CardDefinition` and `CardInstance` across light/dark `RealmTheme` and compact/expanded viewports.
  - What the device keeps of a match must survive a reload at any time: test it also before the first action, when `ReplayRecord.actions` is empty.
  - Text on the table never lies right on a playmat, which can be any picture: put a color of the theme below it. The words of a new turn and of the end of a match are on dark that can be seen through, with a thick outline (`BannerLetters`).
  - What moves draws no long bent path, no blur, and no blend mode that reads what is below it: a browser makes pictures for each of them in every frame, and phones stutter. Use `Meshes` (`band_mesh.dart`), and tint a picture itself (`CardArtTint`).
  - Dragging and other gestures also need tests for an answer of the match that is late, refused, or missing, and for one jump of the pointer. A `key` never depends on what is hovered or held: that rebuilds all below it.
  - Before the review, test a new behavior of the table for each case that it promises: both players, none and one of what it shows, what it leaves out on purpose (such as Leaders), and a change of the match while it is shown. Reviews keep failing on these.
  - Test a row of cards also with far more than usual (30) on the narrowest phone (280 px): hit-test the edges of the card that matters, because a neighbor may cover it.
  - Test what is new on the picture of a card together with all other marks at once (cost, Counter, keywords, upgrades): they share its height, and the printed text stays free.
  - A handle can be "You", and a replay can be seen from the other side: a sentence about a player asks `TableActive.ownSeat` or `ownerOf`, not `viewer.seat` or the handle alone.
  - Replay mode never dispatches gameplay mutations and steps deterministically via `replayToStep`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
