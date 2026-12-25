# packages/tavern_menu

- **Purpose**: Guest menu: browse, filter by allergen, English and Slovenian.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_menu.dart` (`MenuScreen`, `MenuCubit`, `MenuState`, `MenuRepository`, `ApiMenuRepository`, `FakeMenuRepository`, `MenuLanguage`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_menu`.
- **Invariants**: Other features reach an item only through `MenuScreen.itemAction`; Every item always shows its allergens and those of its options, and the filter never hides that list; prices are only displayed here, the server decides them; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
