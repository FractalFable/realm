# packages/corsair_arena

- **Purpose**: Arena: a solo mode in which a player drafts a deck and improves it from match to match.
- **Allowed deps**: `corsair_core`, `flutter_bloc`, `meta`, `realm_client`.
- **Public API**: `lib/corsair_arena.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_arena`.
- **Invariants**:
  - The rules are in `corsair_core` (`ArenaEngine`). Screens only ask it what is possible and pass its steps to `ArenaCubit.act`.
  - An answer to an offer counts only for the offer that the player saw (`steps`).
  - If another tab has changed the kept run, a step only shows that. A match counts once, and even after the player has left.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
