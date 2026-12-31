# packages/corsair_core

- **Purpose**: Pure-Dart card catalog, `<count>x<cardId>` deck parser/validator, deterministic card battle rules engine, wire-safe hidden-info projector, replay runner, neutral starter pack, solo bot, and meta simulator.
- **Allowed deps**: `meta`, `realm_core` only (never Flutter, never `dart:io`, never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/corsair_core.dart`, and `lib/testing.dart` (`lanternPack`, an invented game for tests).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_core`.
- **Invariants**: Pure deterministic reducer (no wall clock, no unseeded RNG); zero copyrighted/trademarked franchise names, images, or hardcoded `http(s)://` URLs; assign instance IDs only *after* shuffling and emit opaque positional IDs for face-down Life slots so `projectGameState` never leaks opponent hand, face-down Life, deck order, `rngState`, or opponent prompt secrets; `imageBaseUrl` requires `https` (or `http` loopback) with non-empty host and `imageUriFor` enforces base-path prefix; total Energy per seat is always conserved at `GameRules.maxEnergy`; all encoders emit `Energy` names only (never legacy `Don` tokens), while `fromJson`/`fromName` decoders continue accepting legacy wire names for stored replays.
- **Card names**: text that names a card uses `CardDefinition.nameWithId`, because different cards have the same name.
- **Long work on the asking thread**: `await` and streams alone never let a browser draw or take a tap; only a timer does. So the time since the last pause has to outlive single calls, as in `LocalPairPlayer`.
- **Web parity**: the same seed gives the same match in JavaScript (`test/web_parity_test.dart` compares both and needs Node), so no negative shifts or products above 2^53.
- **Where the code is**: `game_engine.dart` and `solo_bot.dart` hold the public members; the rest is in parts by topic, as extensions, in `lib/src/engine/` and `lib/src/bot/`. Put new code into the part that fits, not into the main file.
- **Free bots** (`PlanningWeights.isFree`): `decide` hands them every legal move, also useless ones. Whatever picks among those moves for another reason than their score has to leave these out itself (`withoutVoid`, `withoutWaste`).
- **Scores of the Planning bot**: a chance to win counts more in `PlannedMove.scores` with every guess. Whatever compares scores with a fixed number (`BotStyle`, `_quieter`) gets them on its own scale, and limits the loss of the chance itself as well.
- **Effects together**: use the `new-effect` skill for each new effect, cost, or option, and add it to `test/random_effects_test.dart`, which combines all of them at random.
- **A new question in a match**: matches from before it still have to replay. So `MatchTerms` keeps whether a match asks it (`choosersPlace`, with a column on the server); don't guess the missing answer in `replayAction`. And abilities that start each other forever still have to stop, though the question interrupts them (`GameState.abilitySteps`). Test both.
- **A field of an action that is only for the eye** (`PlayCardAction.spot`): bots never set it, so leave it out wherever a person's move is compared with a bot's (`MatchLogReview.otherMoves`, `PlanningBot.distinctMoves`).
- **Tier**: Tier 3 for `lib/`; run `./scripts/changes.py`. Play with the `playtest` skill after a change of the bot, an effect, or a rule.
