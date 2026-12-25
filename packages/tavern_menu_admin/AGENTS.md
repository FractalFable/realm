# packages/tavern_menu_admin

- **Purpose**: Menu editing for Tavern staff: mark items and options as sold out, and for admins change items, categories, and groups of options.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_menu_admin.dart` (`MenuAdminScreen`, `MenuAdminCubit`, `MenuAdminRepository`, `ApiMenuAdminRepository`, `FakeMenuAdminRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_menu_admin`.
- **Invariants**: The server decides who may do what, and this shows its answer; saving an item never changes whether it is sold out; the form keeps translations in languages that it does not show; a venue that does not use options sees nothing about them, and saving an item there leaves them alone; a form stays open until the server has saved it; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
