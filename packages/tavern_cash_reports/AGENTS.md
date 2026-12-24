# packages/tavern_cash_reports

- **Purpose**: What Tavern's staff count at the end of a shift: cash, card payments, and a report to print.
- **Allowed deps**: `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `tavern_protocol`.
- **Public API**: `lib/tavern_cash_reports.dart` (`CashReportsCubit`, `CashReportRepository`, `ApiCashReportRepository`, `FakeCashReportRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_cash_reports`.
- **Invariants**: A report covers exactly the payments that the person saw, so everything is fetched again after each attempt to save, also after an error; what may be counted already is never offered again.
- **Tier**: Tier 4 for what is handed in; run `./scripts/changes.py`.
