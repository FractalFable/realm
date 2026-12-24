/// Turns notifications of orders and calls on and off on a staff member's device.
library;

export 'src/cubit/notifications_cubit.dart';
export 'src/device/no_push_device.dart'
    if (dart.library.js_interop) 'src/device/browser_push_device.dart';
export 'src/device/push_device.dart';
export 'src/repositories/notification_repository.dart';
export 'src/ui/notifications_card.dart';
