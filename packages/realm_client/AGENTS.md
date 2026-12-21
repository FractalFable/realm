# packages/realm_client

- **Purpose**: App-neutral typed HTTP client for Realm endpoints.
- **Allowed deps**: `http`, `realm_core`, `realm_protocol` (never Flutter, never `dart:io`).
- **Public API**: `lib/realm_client.dart` (`ApiClient`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_client`.
- **Invariants**: Expected failures come back as `Err`, never as exceptions; runs in the browser, so no `dart:io`; only feature `repositories/` call it.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
