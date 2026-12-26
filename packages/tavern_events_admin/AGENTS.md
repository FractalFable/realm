# packages/tavern_events_admin

- **Purpose**: Events and photo galleries for Tavern admins, who write and publish them.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`, `tavern_texts`, `web` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_events_admin.dart` (`EventsAdminScreen`, `EventsAdminCubit`, `EventAdminRepository`, `ApiEventAdminRepository`, `FakeEventAdminRepository`, `PhotoPicker`, `BrowserPhotoPicker`, `FakePhotoPicker`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_events_admin`.
- **Invariants**: The server decides who may do what; every photo is drawn again in the browser before it leaves the device, so that the file does not say where it was taken, and the server checks that again; photos go up one after the other, because phones have little memory; a form stays open until the server has saved it, or no longer accepts the person; the forms show the languages that `tavern_texts` says, and offer the rest; every text of the app exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
