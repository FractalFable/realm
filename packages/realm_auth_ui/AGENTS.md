# packages/realm_auth_ui

- **Purpose**: Sign-in screens that every app shares: sign in, setup and invite links, passwords.
- **Allowed deps**: `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/realm_auth_ui.dart` (`SessionCubit`, `AuthRepository`, `AuthProfile`, `ApiAuthRepository`, `FakeAuthRepository`, `SetupScreen`, `InviteScreen`, `AuthGate`, `ConfirmedAdminGate`, `SignedInBar`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_auth_ui`.
- **Invariants**: The server decides when a session ends, and this only follows it; signing out is done only once the server has done it; no password or link token is logged, stored, or put in a state; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
