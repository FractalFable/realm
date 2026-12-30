# Corsair Rules File

How a game goes is data, not code: `corsair_core` runs a JSON file, read by `GameRules.fromJson` (`game_rules.dart`). The neutral built-in game is one, too: [`built_in_rules.dart`](../../packages/corsair_core/lib/src/built_in_rules.dart). Copy it to start a new game. The reader refuses a field or name that it does not know, and a graph in which a match could get stuck, and says where the mistake is.

**Limits**: two players; each has a Leader and plays cards onto a board. Another shape of game needs a new table and bot.

## In a card pack

The pack at `CORSAIR_CARD_PACK_URL` brings its game in the field `rules`. Such a pack hides the built-in cards, as does one with `"replacesBuiltIn": true`, which keeps the built-in rules. It then needs `starterDecks`: `[{"id", "name", "leaderId", "mainDeck": [{"cardId", "count"}]}]`. The first one is for players without a deck, and the bot takes another one if it can.

`CardCatalog` refuses a pack whose starter decks are missing or not legal under its rules, so the server does not start with it. `CardCatalog.fingerprint` covers rules other than the built-in ones. `package:corsair_core/testing.dart` has a small pack with rules for tests.

## Settings

| Part | Fields (`?` = optional; a flag left out is `false`) |
| :--- | :--- |
| top | `format` (always `1`), `id`, `name` |
| `deck` | `minSize`, `maxSize`? (else the same), `copies` of a card, `leaderColors` flag: only cards in the Leader's colors, `empty`: `losesAtOnce`, `losesOnDraw` (when a card is missing), or `nothing` |
| `setup` | `hand`, `extraForSecond`? cards for the second player, `mulligan` flag, `chooseTurnOrder` flag: the winner of the roll chooses, else goes first |
| `energy` | `max` per player, `attachedPower`? that each attached Energy gives, `attachedPowerAlways` flag: also in the opponent's turn |
| `board` | `characters`: most in play, `whenFull`: `replace` one, or `refuse` the new one |
| `life` | `amount`? of cards (else the number on the Leader), `lose`: `nextHit` with none left, or `atZero` |
| `choices`? | `takeOnlyTarget` flag: an effect on up to one card takes the only one that fits without asking; if not, the player may always choose none. In a real match people always choose, even the only card there is (`MatchTerms.choosers`); bots and simulations do not |
| `combat` | `firstTurn`? with attacks, counting both players' turns, `targets`: some of `leader`, `restedCharacters`, `activeCharacters`; flags `whenPlayed`: attack in the turn a card is played, `tieHits`: the same power is enough, `weakerAttackerFalls`: a Character that attacks another one falls if it is not stronger |
| `words`? | What screens call the parts: `energy`, `leader`, `leaders`, `character`, `characters`, `event`, `events`, `stage`, `stages`, `life`, `trash`, `counter`, `trigger`, `triggers`, `knockedOut`. What is left out keeps the built-in word, and a plural is the singular with an "s". The older `resourceLabel` of a pack is stronger than `energy` |
| `keywordNames`? | Other names for keywords, such as `{"rush": "Swift"}` |

Screens read the words from `CardCatalog.words`. The log of a match, the engine's error messages, the built-in voyage, and the standard upgrades of every voyage still use the built-in ones.

## Phases

`turn` and `attack` are state machines: `{"start": <phase>, "phases": {<phase>: {...}}}`. An attack runs inside the phase of the turn in which it was declared. Each phase has:

- `name`? for the screen (else its ID).
- `auto`?: steps that happen by themselves, in order, each with an optional `when`.
- `actions`?: what a player may then do, until they pass. A phase without any goes on at once.
- `next`: the next phase, or a list of exits `{"to": <phase>, "when"?: [...]}`; the first that fits is taken, and the last has no `when`. Following only these last exits must lead to `finish`. `finish` ends the turn or the attack.

| Steps (`do`) | In | What it does for the player whose turn it is |
| :--- | :--- | :--- |
| `readyCards` | turn | Turns rested cards active |
| `returnEnergy` | turn | Brings attached and rested Energy back as active |
| `draw`, `gainEnergy` | turn | `count` cards or Energy |
| `discardDownTo` | turn | They choose cards to trash until `count` are left in hand |
| `trigger` | both | Resolves abilities with this `trigger`: `yourTurnAura`, `endOfTurn`, or `endOfOpponentTurn` (of the other player) in a turn; `whenAttacking` (of the attacker) or `onOpponentAttack` (of the defender's cards) in an attack. Cards with such a trigger need the step |
| `dealDamage` | attack | Compares both sides and applies the result |

Actions of a turn are `play`, `attach`, `activate`, and `attack`. In an attack, a phase has at most one: `block` (skipped if nobody can) or `counter`.

`when` takes the conditions of card abilities, such as `{"kind": "turn", "min": 2}` for "not in the first turn of the match", from the view of the player whose turn it is.

A turn starts by clearing "once per turn" and effects that last until then, and ends by clearing those of this turn; no step is needed.
