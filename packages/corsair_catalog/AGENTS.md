# packages/corsair_catalog

- **Purpose**: Card pack loader, searchable/filterable catalog state (`CatalogCubit`), and zero-IP geometric card frame and inspector UI widgets for Corsair.
- **Allowed deps**: `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`. Never import sibling `corsair_<feature>` packages.
- **Public API** (`lib/corsair_catalog.dart`):
  - Repositories: `CatalogRepository`, `DefaultCatalogRepository`, `FakeCatalogRepository`.
  - State & Cubit: `CatalogState`, `CatalogLoading`, `CatalogReady`, `CatalogCubit`.
  - Widgets & formatters: `CorsairCardFrame`, `CardDetailSheet`, `CatalogScreen` (the app adds what belongs to other features through `headerAction` and `cardActions`), `formatCardColorLabel`, `formatCardTypeLabel`, `formatCardKeywordLabel`, `formatCardAttributeLabel`.
- **Commands**: `dart format packages/corsair_catalog`, `dart analyze --fatal-infos packages/corsair_catalog`, `(cd packages/corsair_catalog && flutter test --reporter=failures-only)`, `./scripts/check.sh --quiet packages/corsair_catalog`.
- **Invariants**:
  - Strict zero-IP: zero trademarked franchise names, copyrighted card codes, or trademarked resource names; always use generic `"Corsair"`, `"Energy"` / `catalog.manifest.resourceLabel`, and `EX01-*` starter cards.
  - Zero hardcoded `http(s)://` URLs in `lib/`. Only render `Image.network` when `catalog.imageUriFor(card) != null`, with automatic fallback to the geometric emblem frame on error or loading.
  - Use the widgets of `realm_ui` with `context.colors` and `context.texts`; no hardcoded screen backgrounds or non-accessible contrast pairs.
  - No code generation; plain Dart 3.14 immutable classes and sealed `CatalogState`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
