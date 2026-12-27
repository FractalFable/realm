# packages/realm_client

- **Purpose**: App-neutral typed HTTP and live-update client for Realm endpoints, and texts kept on the device.
- **Allowed deps**: `http`, `meta`, `realm_core`, `realm_protocol`, `web`, `web_socket` (never Flutter).
- **Public API**: `lib/realm_client.dart` (`ApiClient`, `LiveConnection`, `LiveSignal`, `AppStorage`, `MemoryAppStorage`, `openAppStorage`, `saveTextFile`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_client`.
- **Invariants**: Expected failures come back as `Err`, never as exceptions; a live event is only a hint to fetch again; runs in the browser, so `dart:io` only in files that `lib/realm_client.dart` replaces there, such as `open_app_storage.dart`; only feature `repositories/` call it.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
