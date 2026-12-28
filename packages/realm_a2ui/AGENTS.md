# packages/realm_a2ui

- **Purpose**: App-neutral A2UI surface host wrapping `a2ui_core` and `a2ui_flutter`.
- **Allowed deps**: `flutter`, `material_ui`, `realm_core`, `realm_ui`, `a2ui_core`, `a2ui_flutter` (never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/realm_a2ui.dart`. Every app with a `RealmA2uiHost` gives `A2uiLocalizationsDelegate` to `RealmApp`.
- **Commands**: `(cd packages/realm_a2ui && flutter test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: App-neutral; AI features gracefully gated when disabled; looks like the `RealmStyle` around it, and only here Material's widgets are dressed for the catalog of `a2ui_flutter`; zero hardcoded `http(s)://` URLs in `lib/`.
- **Tier**: Tier 3 (`packages/realm_a2ui/**`).
