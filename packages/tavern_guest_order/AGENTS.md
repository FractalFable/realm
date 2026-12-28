# packages/tavern_guest_order

- **Purpose**: Guest ordering for Tavern: cart, placing an order, how it is doing, a notification when a takeaway order is ready, paying online, and calling the staff.
- **Allowed deps**: `flutter_bloc`, `intl`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `tavern_push_device`, `web`.
- **Public API**: `lib/tavern_guest_order.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/tavern_guest_order`.
- **Invariants**: While nobody knows whether an order arrived, the cart cannot change, and only the same order with the same token is sent again; the token is stored before the order is sent; a guest without a table (`TableCubit.takeaway`) gives a name, and orders only while the server says that the venue is open and takeaway is not paused; a guest at a table types the venue's code if the app or the server says so, and the server checks it; prices here are only what the guest saw, and the server decides; only the server's bill says that something is paid, never the address the guest comes back to; what a guest has chosen and typed stays in the tab, but never the items of an order that may have arrived, or they would order twice; only guests who take away are offered notifications, and the page says that they can close it only once the server knows about each of their orders; the texts of a notification are in the guest app's `web/push_worker.js`; storage keys start with `tavern_guest.`; every text exists in every `GuestLanguage`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
