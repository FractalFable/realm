# packages/tavern_guest_order

- **Purpose**: Guest ordering for Tavern: cart, placing an order, how it is doing, paying online, and calling the staff.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_guest_order.dart` (`TableCubit`, `CartCubit`, `MyOrdersCubit`, `TableCallsCubit`, `BillCubit`, `openPaymentPage`, `GuestOrderRepository`, `ApiGuestOrderRepository`, `FakeGuestOrderRepository`, `OrderTokenStore`, `openOrderTokenStore`, `QuantityButtons`, `OptionsButton`, `CartBar`, `CartPage`, `MyOrdersBar`, `MyOrdersPage`, `TableNotice`, `TableCallButtons`, `BillBar`, `BillPage`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_guest_order`.
- **Invariants**: While nobody knows whether an order arrived, the cart cannot change, and only the same order with the same token is sent again; the token is stored before the order is sent; a guest without a table (`TableCubit.takeaway`) gives a name, and orders only while the server says that the venue is open and takeaway is not paused; a guest at a table types the venue's code if the app or the server says so, and the server checks it; prices here are only what the guest saw, and the server decides; only the server's bill says that something is paid, never the address the guest comes back to; storage keys start with `tavern_guest.`; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
