# packages/tavern_statistics

- **Purpose**: How much the venue sells, for Tavern's admins.
- **Allowed deps**: `flutter_bloc`, `intl`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_statistics.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/tavern_statistics`.
- **Invariants**: The server adds up all sums, and lets only admins see them; a day starts at 5:00 in the time zone of the device, so the hours after midnight belong to the evening before; the till's sales have Tavern's own in them, so the screen shows one or the other and never their sum; the till's days start at midnight; an answer for a period that is no longer shown is dropped; every chart can also be read as a table; a file for the accountant (`AccountantFiles`) goes through the same days and shows the same sums as the screen, and never lets a typed text start like a formula; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
