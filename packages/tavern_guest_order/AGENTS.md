# packages/tavern_guest_order

- **Purpose**: Guest ordering for Tavern: cart, placing an order, how it is doing, and calling the staff.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_guest_order.dart` (`TableCubit`, `CartCubit`, `MyOrdersCubit`, `TableCallsCubit`, `GuestOrderRepository`, `ApiGuestOrderRepository`, `FakeGuestOrderRepository`, `OrderTokenStore`, `openOrderTokenStore`, `QuantityButtons`, `CartBar`, `CartPage`, `MyOrdersBar`, `MyOrdersPage`, `TableNotice`, `TableCallButtons`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_guest_order`.
- **Invariants**: While nobody knows whether an order arrived, the cart cannot change, and only the same order with the same token is sent again; the token is stored before the order is sent; prices here are only what the guest saw, and the server decides; storage keys start with `tavern_guest.`; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
