# packages/realm_ui — Agent Rules

Scoped rules for creating or modifying shared Flutter UI primitives and white-label theming in `packages/realm_ui`.

1. **Our own look, not Material**: Build on `package:flutter/widgets.dart`. Nothing here, in a feature package, or in an app imports `material_ui` or Cupertino; hygiene stops it. The one exception is `realm_a2ui`, whose catalog is made of Material's widgets.
2. **One theme**: a quiet forest, misty by day and moonlit at night. Take colors from `context.colors`, text from `context.texts`, shapes from `RealmStyle.of(context).plate(part, ...)`, icons from `RealmIcons`. Never write a color, font, or radius anywhere else, nor `http(s)://` URLs in `lib/`.
   - The operator's `AppBranding` (Tavern: `VenueBranding`) gives only `brand` and `brandSoft`; `RealmColors` keeps them readable whatever they pick. Everything else is the same for all.
   - **Two finishes**: an app is made of leaves (`RealmFinish.leaf`, the default) or of manga ink (`RealmApp(finish: .ink)`, Corsair). `plate` draws round corners in the first and slanted, cut paper in the second, and `part:` of `RealmPressable` gives the area that lights up the same shape. So write no `BoxDecoration` with corners for a box, a button, or a row. Large areas in ink take `splash`; text never does, because only `brand` is readable. `InkTitle` is the strip for a title, and `RealmPage` draws the shards.
   - The calligraphy (`RealmTexts.hand`) is for titles of 20 pixels and more. `ForestScene` and `SleepingDragon` are for pages with little on them, never behind work.
   - The fonts are cut down to Latin letters, renamed because of their license, and their digits are all as wide.
   - **What scrolls is painted once**: browsers draw all of a page again in each frame, and iPhones only have WebGL 1 there, which makes a new picture of each bent or crossed shape every time. `RealmCard` has a `RepaintBoundary`; a box of your own on a page that scrolls needs one too. Drawings that stand still go into a `StillPicture`. `SmoothTouchBinding.ensureInitialized()`, first in `main` (Corsair does), lets pages follow a finger evenly on an iPhone.
   - **Scroll bars**: `RealmApp` gives everything that scrolls one in `splash` (`RealmScrollBehavior`), so never build a bar of your own.
3. **Required Deliverables per Widget**:
   - A place in [`apps/realm_gallery`](../../apps/realm_gallery), whose test checks contrast, tap targets, labels, and large text for five brands in light and dark, and in both finishes.
   - A test in `test/` for what it does: tap, keyboard, what screen readers hear, and what is off.
   - Interactive widgets are made of `RealmPressable`. Apps put `ValueKey('...')` and `Semantics(identifier: '...')` around them.
   - Text that people may want to copy, such as a list, a rule, or a code, goes into a `RealmSelectionArea`. Controls inside it stay as they are.
4. **Visual & Accessibility Verification**:
   - Look at the gallery: `node scripts/preview_app.mjs realm_gallery --all` takes pictures in light and dark.
   - Assert Flutter's a11y guidelines in widget tests (`textContrastGuideline`, `androidTapTargetGuideline`, `iOSTapTargetGuideline`, `labeledTapTargetGuideline`).
5. **Checks**: Run `(cd packages/realm_ui && flutter test --reporter=failures-only)` and `./scripts/check.sh` from the repository root before review.

See [Testing, Previews & Runtime Debugging](../../docs/TESTING_AND_DEBUGGING.md), [Monorepo & Linting](../../docs/MONOREPO.md), and [Config, Branding & BYOK Secrets](../../docs/CONFIG_AND_SECRETS.md).
