# packages/tavern_fiscal

- **Purpose**: Fiscal receipts from the venue's till, for Tavern staff.
- **Allowed deps**: `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_fiscal.dart` (`FiscalRepository` with `ApiFiscalRepository` and `FakeFiscalRepository`, `FiscalReceiptsCubit`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_fiscal`.
- **Invariants**: A receipt that the till may already have (`FiscalProblem.unclear`) is sent again only after a person confirms that it is not there, and with the version that this person saw; staff who take a bill over make a receipt in the till only after the server has agreed to stop sending it; nothing is sent twice after a double tap.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
