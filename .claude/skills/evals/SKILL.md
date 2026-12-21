---
name: evals
description: "Tests the critic reviewer and the job skills on fixed cases with known answers. Use after changing critic.md, the model it runs on, or a skill that has a case in evals/skills, and when a real bug got past a review."
---

# Evals

They cost about 25,000 tokens per review case and 100,000 per skill case, so run them only for the changes named above, never on ordinary work.

## Reviewer

1. `./scripts/evals.py prepare critic` prints one brief per case. For a small wording change, name the two or three cases it is about, plus one that expects `PASS`.
2. Spawn one `critic` per brief, all in one message, with the brief as the whole prompt and the model from the tier table. Don't hint at the answer.
3. Save each reply, unedited, to the path in its header. Then `./scripts/evals.py grade critic`, with the same case names.
4. Comparing two prompts: agent files may load only at session start, so give the new rule at the top of the brief instead. Run both versions, twice each, because results vary between runs. Keep the new one only if it finds more, with no wrong `FAIL` on the `PASS` cases.

The score matches words, so read any `missed` or `BAD` before you believe it. A `FAIL` on a `PASS` case may be a real bug.

## Job skills

1. `./scripts/evals.py prepare skills <name>` copies your version of the skill into a sandbox and prints the task.
2. Spawn one `general-purpose` agent (`sonnet`) with that task. Ask it to end with what the skill left unclear: that is the most useful result.
3. `./scripts/evals.py grade skills`

## Add a case

When a bug gets past a review, add it: `git diff --no-renames --full-index <parent> <commit> > evals/critic/<name>.patch` from the version that had the bug, and an entry in `cases.json` with the `base` on `develop`, a goal that doesn't give the bug away, and the words that show it was found. Keep about ten cases; replace the ones every version passes.

Report the score lines in the PR.
