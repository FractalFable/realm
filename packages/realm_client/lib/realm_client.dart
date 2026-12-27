/// App-neutral typed HTTP client for Realm endpoints, and storage on the device.
library;

export 'src/api_client.dart';
export 'src/app_storage.dart';
export 'src/live_connection.dart';
export 'src/open_app_storage.dart'
    if (dart.library.js_interop) 'src/open_app_storage_web.dart';
export 'src/save_text_file.dart'
    if (dart.library.js_interop) 'src/save_text_file_web.dart';
