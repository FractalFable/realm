# packages/tavern_notifications

- **Purpose**: Turns notifications of orders and calls on and off on a staff member's device.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_notifications.dart` (`NotificationsCard`, `NotificationsCubit` and its states, `PushDevice`, `BrowserPushDevice`, `FakePushDevice`, `NotificationRepository`, `ApiNotificationRepository`, `FakeNotificationRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_notifications`.
- **Invariants**: The app calls `start` after every sign-in and `stop` after every sign-out, because the server forgets the device with the session, and the browser does not. `turnOn` asks the browser before it waits for anything, or Safari refuses. `BrowserPushDevice` never throws. Every text exists in English and Slovenian, also in the staff app's `web/push_worker.js`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
