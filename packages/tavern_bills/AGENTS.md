# packages/tavern_bills

- **Purpose**: The open bills that Tavern staff close, split and move, and the online payments that they give back.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_bills.dart` (`BillsScreen`, `openBill`, `BillsCubit`, `BillsState`, `PaymentResult`, `BillRepository`, `ApiBillRepository`, `FakeBillRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_bills`.
- **Invariants**: A payment whose answer got lost keeps its `PaymentKey` until the server has confirmed or refused it, also when the bill closes meanwhile, and no other payment for that bill is sent before that; one that was refused in the end is shown until somebody has seen it; the amount that is sent is the one that the waiter confirmed; the server decides what is due; live events are only hints, so the cubit fetches at the start, after every connect, event and change, and every 20 seconds without a connection; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
