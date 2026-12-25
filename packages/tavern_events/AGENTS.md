# packages/tavern_events

- **Purpose**: What is on at a Tavern venue, and photos of it, for guests.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_events.dart` (`EventsButton`, `EventsCubit`, `EventRepository`, `ApiEventRepository`, `FakeEventRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_events`.
- **Invariants**: The button takes no space while there is nothing to show, and no error about events reaches a guest; the app leaves out events that have ended, because the server does not know the venue's time zone; photos load only when they come onto the screen; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
