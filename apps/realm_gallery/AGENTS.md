# apps/realm_gallery

- **Purpose**: One page with every component of `realm_ui`, in light and dark and with several brand colors, to look at and to test. Not deployed.
- **Allowed deps**: `realm_core`, `realm_ui`. No `material_ui`: this app proves that the library stands on its own.
- **Invariants**: Every new component of `realm_ui` gets a place in `lib/src/`; the test then checks its contrast, size, and labels for all brands.
- **Commands**: `(cd apps/realm_gallery && flutter test --reporter=failures-only)`, `node scripts/run_flows.mjs realm_gallery`, `(cd apps/realm_gallery && flutter run -d chrome)`.
- **Tier**: Tier 2.
