# packages/realm_client

- **Purpose**: App-neutral typed HTTP and live-update client for Realm endpoints, texts kept on the device, and the session of an app that is no page.
- **Allowed deps**: `ffi`, `http`, `meta`, `realm_core`, `realm_protocol`, `web`, `web_socket` (never Flutter).
- **Public API**: `lib/realm_client.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/realm_client`.
- **Invariants**: Expected failures come back as `Err`, never as exceptions; a live event is only a hint to fetch again; runs in the browser, so `dart:io` only in files that `lib/realm_client.dart` replaces there, such as `open_app_storage.dart`; only feature `repositories/` call it. An app that also runs outside a browser opens every connection through its `ServerSession`, or the server refuses it. In a browser, a WebSocket from there is given up when it does not open, so that it does not block later ones.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
