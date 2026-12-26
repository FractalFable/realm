# packages/realm_ui — Agent Rules

Scoped rules for creating or modifying shared Flutter UI primitives and white-label theming in `packages/realm_ui`.

1. **Our own look, not Material**: Build on `package:flutter/widgets.dart`. Only `theme/material_theme.dart` (which dresses the screens that still use Material), the lookup in `RealmStyle.of`, and code from before may import `package:material_ui/material_ui.dart`.
2. **One theme**: a quiet forest, misty by day and moonlit at night. Take colors from `context.colors`, text from `context.texts`, corners from `Leaf`. Never write a color, font, or radius anywhere else, nor `http(s)://` URLs in `lib/`.
   - The operator's `AppBranding` (Tavern: `VenueBranding`) gives only `brand` and `brandSoft`; `RealmColors` keeps them readable whatever they pick. Everything else is the same for all.
   - The calligraphy (`RealmTexts.hand`) is for titles of 20 pixels and more. `ForestScene` and `SleepingDragon` are for pages with little on them, never behind work.
   - The fonts are cut down to Latin letters, renamed because of their license, and their digits are all as wide.
3. **Required Deliverables per Widget**:
   - **Widget test** in `test/` verifying both **light + dark** brightness and at least two distinct `AppBranding` seed colors.
   - **Widget Preview** using `@Preview` / `@MultiPreview` from `package:flutter/widget_previews.dart` with neutral `Example Venue` branding and explicit `size` constraints (no `dart:io` or `dart:ffi`).
   - **Testability & A11y**: Stable `ValueKey('...')` and `Semantics(identifier: '...', label: '...')` on interactive controls and icon-only buttons.
4. **Visual & Accessibility Verification**:
   - Optional: run `flutter widget-preview start` as a background process inside `packages/realm_ui` and inspect screenshots of the previews (Flutter renders to a canvas, so use screenshots, not DOM selectors).
   - Assert Flutter's a11y guidelines in widget tests (`textContrastGuideline`, `androidTapTargetGuideline`, `iOSTapTargetGuideline`, `labeledTapTargetGuideline`).
5. **Checks**: Run `(cd packages/realm_ui && flutter test --reporter=failures-only)` and `./scripts/check.sh` from the repository root before review.

See [Testing, Previews & Runtime Debugging](../../docs/TESTING_AND_DEBUGGING.md), [Monorepo & Linting](../../docs/MONOREPO.md), and [Config, Branding & BYOK Secrets](../../docs/CONFIG_AND_SECRETS.md).
