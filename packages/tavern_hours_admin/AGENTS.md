# packages/tavern_hours_admin

- **Purpose**: When a Tavern venue is open, for admins to change.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `tavern_texts`.
- **Public API**: `lib/tavern_hours_admin.dart` (`HoursAdminScreen`, `HoursAdminCubit`, `HoursAdminRepository`, `ApiHoursAdminRepository`, `FakeHoursAdminRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_hours_admin`.
- **Invariants**: An empty week means that nobody has entered hours, not that the venue is closed, so do not show it as closed; past special days stay on the server and are not shown; the forms show the languages that `tavern_texts` says, and offer the rest; every text of the app exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
