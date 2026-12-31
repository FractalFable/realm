# packages/corsair_tournaments

- **Purpose**: Tournaments between the players of a server: sign-up, pairings, standings, and the bracket.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_tournaments.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_tournaments`.
- **Invariants**: The server decides everything; this shows what it says and asks again after each change. A newer answer is never replaced by an older one, and one for another account is dropped. A player hears of their next game on every page (`TournamentNotice`), and the app does not restart while they are in a tournament (`TournamentsCubit.isPlaying`). See [Tournaments](../../docs/apps/corsair/tournaments.md).
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
