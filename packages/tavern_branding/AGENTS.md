# packages/tavern_branding

- **Purpose**: What a Tavern venue is called and how its apps look, for admins to change.
- **Allowed deps**: `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_branding.dart` (`BrandingCubit`, `BrandingRepository`, `ApiBrandingRepository`, `FakeBrandingRepository`, `LogoPicker`, `BrowserLogoPicker`, `FakeLogoPicker`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_branding`.
- **Invariants**: A logo leaves the device only as a new PNG drawing without anything else from its file.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
