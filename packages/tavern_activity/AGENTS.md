# packages/tavern_activity

- **Purpose**: Who gave discounts, removed something, gave money back, or changed the menu, the settings or staff accounts, for Tavern's admins.
- **Allowed deps**: `flutter_bloc`, `intl`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_activity.dart` (`ActivityScreen`, `ActivityCubit`, `ActivityRepository`, `ApiActivityRepository`, `FakeActivityRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_activity`.
- **Invariants**: Only what the server has stored is shown, and the screen says what is missing from it; only admins see it; an answer for a choice that is no longer shown is dropped; a failed refresh keeps the last answer; every text exists in English and Slovenian.
- **A new kind of entry**: test the first save (nothing before it), the same save again (no entry), and one with parts that this version does not know (after a rollback). Also check its text for a change with only some of the fields.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
