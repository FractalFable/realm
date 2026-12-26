# packages/tavern_bills

- **Purpose**: The open bills that Tavern staff close, split, move and take items off, the payments that they undo, and the money that they give back.
- **Allowed deps**: `flutter_bloc`, `intl`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_bills.dart` (`BillsScreen`, `openBill`, `BillsCubit`, `BillsState`, `PaidBillsCubit`, `PaymentResult`, `BillRepository`, `ApiBillRepository`, `FakeBillRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_bills`.
- **Invariants**: A payment whose answer got lost keeps its `PaymentKey` until the server has confirmed or refused it, also when the bill closes meanwhile, and no other payment for that bill is sent before that; one that was refused in the end is shown until somebody has seen it; a refund without an answer keeps its key in the same way, also after its dialog is closed; a change that was not sent never looks like a success; an item is removed by its position in the order together with the count the waiter saw, and picked items are kept by that position, so a removal never changes what a guest pays for;; the amount that is sent is the one that the waiter confirmed; the server decides what is due; live events are only hints, so the cubit fetches at the start, after every connect, event and change, and every 20 seconds without a connection; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
