# packages/tavern_staff_admin

- **Purpose**: Staff accounts for Tavern admins: add by link or QR code, change roles, disable.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `qr`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_staff_admin.dart` (`StaffListCubit`, `StaffRepository`, `ApiStaffRepository`, `FakeStaffRepository`, `StaffAdminScreen`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_staff_admin`.
- **Invariants**: The server decides who may do what, and this shows its answer; an invite token is shown once and never logged or stored; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
