# packages/corsair_results

- **Purpose**: The player's own results in Corsair: win rates per deck, against each opposing Leader, and going first or second.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_results.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_results`.
- **Invariants**: Every rate stands next to its number of matches. What counts is decided by `PlayedResult.of` in `corsair_core` (matches against the bot) and by the server (`listMatchResults`), not here. The app gives the results on the device to `ApiResultRepository`, because features do not import each other. Leaders are named with their card number. Text on a color of a Leader goes onto a `tintedSurface`, which keeps it readable.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
