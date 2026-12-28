# packages/tavern_push_device

- **Purpose**: Turns notifications on and off in the browser that a Tavern app runs in.
- **Allowed deps**: `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_push_device.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/tavern_push_device`.
- **Invariants**: `BrowserPushDevice` never throws, and asks the browser before it waits for anything, or Safari refuses. The guest app is at `/` and the staff app below it, so it only ever touches the service worker of its own page. The features that use it (`tavern_notifications` for staff, `tavern_guest_order` for guests) decide who is told what.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
