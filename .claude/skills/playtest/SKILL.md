---
name: playtest
description: "Plays Corsair matches and reads them move by move, to find bad moves of the bot and effects that do the wrong thing. Use once at the end of each piece of work that changes the bot, a card's effect, or a rule of the game, before saying that it is done."
---

# Playtest

Tests and random matches find what breaks. They don't see a card that does the wrong thing, or a bot that plays badly: the owner found those by playing. So play before they do. Once per piece of work, not per PR.

## 1. Play

Real cards are in a private repository, which is cloned beside this one if this session has it (`ls ../*/bin/playtest.dart`). Its README, "Playtest", has the options and how to try this folder's engine before it is merged.

```bash
cd <that folder>
dart run bin/playtest.dart --out build/before    # on the merged engine, before your change
dart run bin/playtest.dart --out build/after     # the same matches with your change
diff -r build/before build/after | grep -v '  ~ ' | head -50
```

- **Bot**: at least 6 matches with different Leaders, and the Leaders and situations that the request was about.
- **Effect or rule**: also `--card <id>` with the card itself, and with two others whose text has the same words. Look for those in the card files: what was wrong on one card is often wrong on all that say the same.

Without that folder, play the built-in decks by hand with the `preview` skill, and say in your report that no real cards were tried.

## 2. Read

Read at least 3 whole matches, not only where the card appears: `grep -v '  ~ ' <file>`. The lines with `~` are what the bot thought. Look at them where a move seems wrong. Ask at each move:

| For the bot | For an effect |
| :--- | :--- |
| Would a good player do this? Is there a plainly better move, such as a win this turn? | Is this what the card's text says, word for word: who, how many, "up to", "may", until when? |
| Did it spend a card, Energy, or an attack for nothing, or hold back what it could use? | Did it happen when it should, once, and only if its condition held? |
| Did it take the harm of an effect when it could have refused? | Were costs paid first, and by the right player? |
| Did it block, counter, and keep its hand sensibly? | Does the log say it so that a player would understand? |

One odd move can have a reason that you don't see. The same odd move twice, or one that the bot's own numbers can't explain, is a finding.

## 3. Use it by hand

For a card's effect, also play the card in the app with the `preview` skill and `--cards <that folder> --large`: can it be used, does the prompt say what to choose, and can everything on the card be read? The bot never sees a missing button.

## 4. Report

- Write a list: match file and `#` of the step, what happened, what should have happened.
- Fix what your work caused, and what is small. Add a test for each, with invented cards. Tell the owner about the rest in one list.
- In the PR of this repository, write only counts and what was wrong in general. **Names, numbers, texts, and pictures of real cards stay out of it, also out of screenshots.** They belong in the private repository and in messages to the owner.
