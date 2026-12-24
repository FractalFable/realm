# packages/tavern_shifts

- **Purpose**: The staff's shift schedule for Tavern: everyone sees the week, admins plan it.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_shifts.dart` (`ShiftsScreen`, `ShiftsCubit`, `ShiftRepository`, `ApiShiftRepository`, `FakeShiftRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_shifts`.
- **Invariants**: The server decides who may do what, and `isAdmin` only hides what it would refuse; an answer for a week that is no longer shown is dropped; times are the venue's local time and are never converted; a form stays open until the server has saved it; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
