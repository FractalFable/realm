# packages/tavern_order_board

- **Purpose**: The live board where Tavern staff see orders and move them on, see which guests call them, and pause takeaway.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_order_board.dart` (`OrderBoardScreen`, `OrderBoardCubit`, `OrderBoard`, `OrderBoardRepository`, `ApiOrderBoardRepository`, `FakeOrderBoardRepository`, `TakeawayCubit`, `TakeawayBar`, `playChime`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_order_board`.
- **Invariants**: The server decides who may move an order, and where to; live events are only hints, so the board fetches at the start, after every connect, after every event, after every move, and every 20 seconds without a connection; orders and calls are fetched together, over one live connection; takeaway is asked for on its own, every 30 seconds too, because no event says that the venue has closed; each order and call rings once, and none on the first load, or if it was taken on this device (`quietly`); every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
