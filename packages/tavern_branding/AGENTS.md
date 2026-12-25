# packages/tavern_branding

- **Purpose**: What a Tavern venue is called and how its apps look, for admins to change.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_branding.dart` (`BrandingScreen`, `BrandingCubit`, `BrandingRepository`, `ApiBrandingRepository`, `FakeBrandingRepository`, `LogoPicker`, `BrowserLogoPicker`, `FakeLogoPicker`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_branding`.
- **Invariants**: The preview uses `buildRealmTheme`, as the apps do, so it never promises other colors; a logo leaves the device only as a new PNG drawing without anything else from its file; typing survives a new logo and a failed save; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
