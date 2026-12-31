---
name: new-effect
description: "Adds or changes an effect, cost, condition, trigger, or option of Corsair's cards, so that it also works together with all the others. Use for any change to what cards can do in packages/corsair_core, and for a card that does something wrong because the engine lacks a part."
---

# New effect

An effect that works alone is half of the work. Almost every first review failed because of what it did **together** with an older one. So start with the neighbors.

## 1. List the neighbors

Open `lib/src/ability.dart` and the parts of it in `lib/src/ability/`, and write down, before you build, each part that:

- does the same thing in another way (as an effect, a cost, an attack, or a rule of the game)
- takes from the same place: hand, Life, deck, trash, active, rested, or attached Energy
- can come right before or after it in one ability, or can replace or repeat it

## 2. Answer these for each neighbor

| Question | What went wrong before |
| :--- | :--- |
| **Costs**: can the player pay all of them together, in the order in which the engine takes them? | Two costs were checked one by one, and together took more than there was. A cost that the player chooses last was checked before the others had changed the board |
| **Two with one name**: can a card get an ability, or an option, beside its own with the same ID? | After the player declined its own, the given one was never offered |
| **"The" cost, "the" card**: if the effect speaks of one, what if the ability has several, or has done it before? | "The card that paid" was bound to the wrong one of two costs, and still known after the card had come back as a new one |
| **Same option**: if an older check is about one effect, does it have to cover this one? | A check knew one effect with "any number", and a second one got that option |
| **Forbidden**: does everything that forbids or prevents this also stop it here, as a cost too? | "Cannot add Life to the hand" stopped the effect, but not the cost that did the same |
| **Replaced**: if the K.O. or the move does not happen, what do the later steps see? | The number that the next step counts got lost when a K.O. was replaced |
| **Without an attack**: did an older part mean "in battle" when it said "damage" or "Life lost"? | Damage by an effect was taken for an attack |
| **Old fields**: which older fields contradict the new one? The loader has to refuse each | A new flag was ignored next to an older field |
| **Itself**: can it start itself, or two cards each other? Can it reach a Stage, a Leader, a card that has just left? | Abilities went on forever, and Energy on a Stage was lost |
| **Left play**: does something ask about a card in the hand or the trash? It is a new card there, without what effects gave it in play, but with its own always-on abilities | A cheaper Character was K.O.'d, still counted as cheaper in the trash, and brought itself back |
| **Turn end and origin**: does it end with the right turn, and does the engine still know where the card came from? | The zone that a card came from was forgotten once the card had passed another one |

## 3. Build all of its parts in one PR

1. The type in the part of `lib/src/ability/` that fits, with `fromJson` and `toJson`, and the engine in `lib/src/engine/`
2. The loader (`card_catalog/ability_checks.dart`): refuse what the engine would play wrong
3. **The bot** (`lib/src/bot/`): what it chooses, for its own cards and for the opponent's, and what a card with this is worth. An option that harms its player is declined. If a rule moves, the bot uses the moved one in the same PR
4. The hidden information: what each player may see (`projector.dart`), and one log line that says what happened
5. The screen: a new prompt or a longer text at the sizes of the `preview` skill
6. `docs/apps/corsair/effects.md`, one line where its neighbors are

## 4. Prove it

- One test for each answer of section 2 that applies, with invented cards
- **Add it to `test/random_effects_test.dart`**, with all its options, or it never meets the others there. Run `EFFECT_ROUNDS=2000 dart test test/random_effects_test.dart`. A failure prints a seed. Fix what it finds, also if it is older than your change, and keep a small test of it
- The `playtest` skill at the end of the piece, with the card and with others that have the same words

In the PR, name the neighbors that you checked. If the first review fails on one that you missed, its cause is `interaction`; add the question to section 2 if it is a new one.
