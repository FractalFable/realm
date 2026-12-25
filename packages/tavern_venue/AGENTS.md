# packages/tavern_venue

- **Purpose**: Venue details for every Tavern app: branding at startup, opening hours.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_venue.dart` (`VenueGate`, `VenueTitle`, `OpeningHoursButton`, `OpenNowListener`, `VenueCubit`, `OpeningHoursCubit`, `VenueRepository`, `ApiVenueRepository`, `FakeVenueRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_venue`.
- **Invariants**: No app shows a name or color before the server has sent the venue's own; missing opening hours never block the app, and count neither as open nor as closed; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
