# packages/tavern_cash_reports

- **Purpose**: What Tavern's staff count at the end of a shift: cash, card payments, and a report to print.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_cash_reports.dart` (`CashReportsScreen`, `CashReportsCubit`, `CashReportRepository`, `ApiCashReportRepository`, `FakeCashReportRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_cash_reports`.
- **Invariants**: A report covers exactly the payments that the person saw, so after a conflict the form shows the new amounts and keeps what is typed; a report cannot be changed, and the form says so; every text on the printed page is escaped, because the page runs on the app's own origin; every text exists in English and Slovenian.
- **Tier**: Tier 4 for what is handed in; run `./scripts/changes.py`.
