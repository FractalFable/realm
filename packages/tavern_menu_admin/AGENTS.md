# packages/tavern_menu_admin

- **Purpose**: Menu editing for Tavern staff: mark items and options as sold out, and for admins change items, categories, and groups of options, say when things cost less (happy hours), or import the menu from a [spreadsheet](../../docs/apps/TAVERN_MENU_SPREADSHEET.md).
- **Allowed deps**: `flutter_bloc`, `intl`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `tavern_texts`, `web`.
- **Public API**: `lib/tavern_menu_admin.dart` (`MenuAdminScreen`, `MenuAdminCubit`, `MenuAdminRepository`, `ApiMenuAdminRepository`, `FakeMenuAdminRepository`, `SpreadsheetFiles`, `BrowserSpreadsheetFiles`, `FakeSpreadsheetFiles`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_menu_admin`.
- **Invariants**: The server decides who may do what, and this shows its answer; saving an item never changes whether it is sold out; the forms show English, Slovenian, and every other `GuestLanguage` that the menu already uses, and offer the rest; they keep translations in languages that they do not show; a venue that does not use options sees nothing about them, and saving an item there leaves them alone; prices in forms are the regular ones, never those of a happy hour; an import happens only after the admin has seen what it does; a form stays open until the server has saved it; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
