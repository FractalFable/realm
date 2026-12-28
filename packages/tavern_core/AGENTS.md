# packages/tavern_core

- **Purpose**: Pure-Dart pub and restaurant domain primitives for Tavern.
- **Allowed deps**: `meta`, `realm_core` only (no Flutter, no `dart:io`, no HTTP, no `grimoire_*`).
- **Public API**: `lib/tavern_core.dart`. It also exports `Venue*` and `HostingMode` from `realm_core`.
- **Commands**: `(cd packages/tavern_core && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: `Allergen` is the EU Annex II list, so never add, drop, or reorder values without a law change; all money arithmetic uses integer minor units (`Money.minorUnits`, divided by 10 to the power of `decimalDigits` only for display); table codes are unguessable (`>= 12` URL-safe chars), and a `VenueCode` is not, so whatever checks one limits wrong tries; zero fixed venue brands.
- **Tier**: Tier 3 (`packages/tavern_core/**`; money types require careful validation).
