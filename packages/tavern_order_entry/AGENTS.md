# packages/tavern_order_entry

- **Purpose**: Tavern staff take orders for guests at a table, or by name for somebody without one.
- **Allowed deps**: `flutter_bloc`, `intl`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_order_entry.dart` (`OrderEntryButton`, `OrderEntryPage`, `OrderEntryCubit`, `OrderEntryRepository`, `ApiOrderEntryRepository`, `FakeOrderEntryRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_order_entry`.
- **Invariants**: While nobody knows whether an order arrived, it cannot change, and only the same order with the same token is sent again; the app keeps the `OrderEntryCubit` for as long as somebody is signed in, so that such an order is not forgotten; a refusal of the person (401 or 403) to a second try says nothing about the first one; the server decides about prices, and the page never drops an item without saying so, so after a refusal nothing can change until the newer menu is there; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
