# packages/tavern_features_admin

- **Purpose**: Which optional parts of Tavern a venue wants, for admins to change.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_features_admin.dart` (`FeaturesScreen`, `FeaturesCubit`, `FeatureRepository`, `ApiFeatureRepository`, `FakeFeatureRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_features_admin`.
- **Invariants**: `FeaturesDto.needOf` decides what a feature lacks, never this package; what can only be fixed by another switch disables the switch, and what the admin can enter opens a form; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
