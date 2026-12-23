# packages/realm_client

- **Purpose**: App-neutral typed HTTP and live-update client for Realm endpoints.
- **Allowed deps**: `http`, `meta`, `realm_core`, `realm_protocol`, `web_socket` (never Flutter, never `dart:io`).
- **Public API**: `lib/realm_client.dart` (`ApiClient`, `LiveConnection`, `LiveSignal`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_client`.
- **Invariants**: Expected failures come back as `Err`, never as exceptions; a live event is only a hint to fetch again; runs in the browser, so no `dart:io`; only feature `repositories/` call it.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
