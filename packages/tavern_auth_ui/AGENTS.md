# packages/tavern_auth_ui

- **Purpose**: Sign-in screens for Tavern staff: sign in, setup and invite links, passwords.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_protocol`.
- **Public API**: `lib/tavern_auth_ui.dart` (`SessionCubit`, `AuthRepository`, `ApiAuthRepository`, `FakeAuthRepository`, `SetupScreen`, `InviteScreen`, `AuthGate`, `ConfirmedAdminGate`, `SignedInBar`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_auth_ui`.
- **Invariants**: The server decides when a session ends, and this only follows it; signing out is done only once the server has done it; no password or link token is logged, stored, or put in a state; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
