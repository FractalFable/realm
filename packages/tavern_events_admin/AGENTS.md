# packages/tavern_events_admin

- **Purpose**: Events and photo galleries for Tavern admins, who write and publish them.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_events_admin.dart` (`EventsAdminCubit`, `EventAdminRepository`, `ApiEventAdminRepository`, `FakeEventAdminRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_events_admin`.
- **Invariants**: The server decides who may do what; a form stays open until the server has saved it; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
