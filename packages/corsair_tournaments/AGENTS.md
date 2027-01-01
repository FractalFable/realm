# packages/corsair_tournaments

- **Purpose**: Tournaments between the players of a server or against bots: sign-up, pairings, standings, and the bracket.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_tournaments.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_tournaments`.
- **Invariants**: Of online tournaments, the server decides everything; this shows what it says and asks again after each change. A newer answer is never replaced by an older one, and one for another account is dropped. A player hears of their next game on every page (`TournamentNotice`), and the app does not restart while they are in a tournament (`TournamentsCubit.isPlaying`). A tournament against bots needs no server, and nothing of it is lost when the app closes (`BotTournamentCubit`). See [Tournaments](../../docs/apps/corsair/tournaments.md).
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
