# packages/tavern_reservations_admin

- **Purpose**: The tables that guests of a Tavern venue want to reserve, for its staff.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_reservations_admin.dart` (`StaffReservationsScreen`, `StaffReservationsCubit`, `StaffReservationRepository`, `ApiStaffReservationRepository`, `FakeStaffReservationRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_reservations_admin`.
- **Invariants**: Staff can take back every answer, and only the guest cancels; times are what the venue's clock shows, in a UTC `DateTime`, so never convert them, and compare them only with `ReservationListDto.now`; if the server cannot be reached, the last list stays and says that it may be out of date.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
