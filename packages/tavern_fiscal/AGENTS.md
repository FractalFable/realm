# packages/tavern_fiscal

- **Purpose**: Fiscal receipts from the venue's till, for Tavern staff.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_fiscal.dart` (`FiscalRepository` with `ApiFiscalRepository` and `FakeFiscalRepository`, `FiscalReceiptsCubit`, `FiscalReceiptsScreen`, `FiscalSetupCubit`, `FiscalSetupScreen`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_fiscal`.
- **Invariants**: A receipt that the till may already have (`FiscalProblem.unclear`) is sent again only after a person confirms that it is not there, and with the version that this person saw; staff who take a bill over make a receipt in the till only after the server has agreed to stop sending it; the till is turned on only after a warning that every sale is real; nothing is sent twice after a double tap; what staff have to correct in the till stays on the list until a person says that it is done; `detail` is shown as it is, never parsed, and not for `FiscalProblem.articles`, where it holds ids.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
