# packages/tavern_core

- **Purpose**: Pure-Dart pub and restaurant domain primitives for Tavern.
- **Allowed deps**: `meta`, `realm_core` only (no Flutter, no `dart:io`, no HTTP, no `grimoire_*`).
- **Public API**: `lib/tavern_core.dart` (`Allergen`, `Money`, `LocalizedText`, `OpeningPeriod`, `Weekday`, `TableCallKind`, `EventTime`, `isEventTitle`, `isEventDescription`, `FiscalStatus`, `FiscalProblem`, `FiscalCorrectionKind`, `TableCode`, `TableSpot`, `TableShape`, `OrderToken`, `OrderStatus`, `PrepStation`, `PaymentMethod`, `OnlinePaymentStatus`, `PaymentKey`, `equalShare`, `CashReportScope`, `isCashAmount`, `cashPieces`, `normalizeCashReportNote`, `normalizeOrderNote`, `normalizeDisplayName`, `normalizeTableName`, `normalizeShiftName`, `normalizeRecipeName`, `normalizeRecipeYield`, `normalizeRecipeIngredients`, `normalizeRecipeSteps`, `mondayOf`, `parseTypedTime`, `StockLevel`, `normalizeStockName`, `isStockCount`, `isContainerSize`, `isStockUse`, `isMenuName`, `isMenuDescription`, `isMenuPrice`, re-exported `Venue*` and `HostingMode`).
- **Commands**: `(cd packages/tavern_core && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: `Allergen` is the EU Annex II list, so never add, drop, or reorder values without a law change; all money arithmetic uses integer minor units (`Money.minorUnits`, divided by 10 to the power of `decimalDigits` only for display); table codes are unguessable (`>= 12` URL-safe chars); zero fixed venue brands.
- **Tier**: Tier 3 (`packages/tavern_core/**`; money types require careful validation).
