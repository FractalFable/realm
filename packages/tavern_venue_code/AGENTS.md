# packages/tavern_venue_code

- **Purpose**: The code that guests of a Tavern venue need to order at a table, for its staff.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_venue_code.dart` (`VenueCodeBar`, `VenueCodeCubit`, `VenueCodeRepository`, `ApiVenueCodeRepository`, `FakeVenueCodeRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_venue_code`.
- **Invariants**: An old code is never shown as if it were right: after a failed fetch the bar says so; the code changes only after a question, because guests with the old one can no longer order; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
