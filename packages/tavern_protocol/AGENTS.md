# packages/tavern_protocol

- **Purpose**: Tavern DTOs and typed endpoints shared by the server and the apps.
- **Allowed deps**: `meta`, `realm_core`, `realm_protocol`, `tavern_core` (never Flutter, never `dart:io`).
- **Public API**: `lib/tavern_protocol.dart` (`getMenu`, `getVenueBootstrap`, `getOpeningHours`, `MenuDto`, `MenuCategoryDto`, `MenuItemDto`, `OpeningHoursDto`, `SpecialDayDto`, for API keys `src/integrations.dart` and its endpoints, for editing the menu `src/menu_editing.dart` and its endpoints, for orders `src/orders.dart`, for what the bar and the kitchen have to make `src/tickets.dart` and its endpoints, for bills `src/bills.dart`, for what staff count at the end of a shift `src/cash_reports.dart` and its endpoints, for tables `src/tables.dart` and its endpoints, for the shift schedule `src/shifts.dart` and its endpoints, for the sales statistics `src/statistics.dart` and its endpoint, for calls to the staff `src/table_calls.dart` and its endpoints, and for staff `getMyProfile`, `getStaff`, `addStaff`, `updateStaff`, `inviteStaffAgain`, `setIdleLimit` with their DTOs in `src/staff.dart`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_protocol`.
- **Invariants**: Everything that crosses the wire is defined here once; decoding throws `ArgumentError` naming the bad field; prices are never negative and share one currency per menu; sold-out items stay in the menu with `isAvailable: false`; opening hours are in the venue's local time, and overlap only where a special day meets a normal one.
- **Tier**: at least Tier 3; run `./scripts/changes.py`.
