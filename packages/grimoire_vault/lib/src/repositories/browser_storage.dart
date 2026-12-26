import 'outbox.dart';

/// Where this device keeps unsent changes. Outside a browser, only in memory.
DeviceStorage openDeviceStorage() => MemoryStorage();
