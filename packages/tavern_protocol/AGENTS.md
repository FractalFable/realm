# packages/tavern_protocol

- **Purpose**: Tavern DTOs and typed endpoints shared by the server and the apps.
- **Allowed deps**: `meta`, `realm_core`, `realm_protocol`, `tavern_core` (never Flutter, never `dart:io`).
- **Public API**: `lib/tavern_protocol.dart`. `lib/src/` has a file with the DTOs of most topics, such as `orders.dart`, and its endpoints beside it. Less obvious: `menu_import.dart` and `menu_csv.dart` are the menu as a spreadsheet, `bill_discounts.dart` belongs to `bills.dart`, and `integrations.dart` is for the owner's API keys of outside services.
- **Commands**: `./scripts/check.sh --quiet packages/tavern_protocol`.
- **Invariants**: Everything that crosses the wire is defined here once; decoding throws `ArgumentError` naming the bad field; `MenuItemDto.price` is the regular price, and apps show and add up `currentPrice`; prices are never negative and share one currency per menu; sold-out items stay in the menu with `isAvailable: false`; only `pickOptions` decides which options an item can have, in the apps and on the server; opening hours are in the venue's local time, and overlap only where a special day meets a normal one; the time of a reservation is what the venue's clock shows, in a UTC `DateTime`, so never convert it with `toLocal`.
- **Tier**: at least Tier 3; run `./scripts/changes.py`.
