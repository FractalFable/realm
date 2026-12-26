# packages/tavern_auth_ui

- **Purpose**: Sign-in for Tavern staff: the screens of `realm_auth_ui`, with the names from their profiles.
- **Allowed deps**: `realm_auth_ui`, `realm_client`, `realm_protocol`, `tavern_protocol`.
- **Public API**: `lib/tavern_auth_ui.dart` (`tavernAuthRepository`, and everything from `realm_auth_ui`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_auth_ui`.
- **Invariants**: Only what depends on Tavern belongs here; the screens and the session are in `realm_auth_ui`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
