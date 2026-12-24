# packages/tavern_bills

- **Purpose**: The open bills that Tavern staff close, split and move.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_bills.dart` (`BillRepository`, `ApiBillRepository`, `FakeBillRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_bills`.
- **Invariants**: Sending a payment with the same `PaymentKey` again never counts it twice; the fake refuses what the server refuses.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
