import 'offline_copy.dart';

/// Where this device keeps its copy of the notes. Outside a browser, only in
/// memory.
OfflineStorage openOfflineStorage() => MemoryOfflineStorage();
