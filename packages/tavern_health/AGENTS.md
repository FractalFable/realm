# packages/tavern_health

- **Purpose**: Whether the server of a Tavern venue is working, for its admins.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_health.dart` (`HealthScreen`, `HealthCubit`, `HealthRepository`, `ApiHealthRepository`, `FakeHealthRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_health`.
- **Invariants**: Ages count from the server's `checkedAt`, never from the clock of the device; a service that nobody has used yet is not called working; every state has words and an icon, never only a color; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
