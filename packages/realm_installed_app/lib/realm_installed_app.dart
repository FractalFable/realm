/// An app that somebody installed on Windows from one file: which server it
/// belongs to, and its updates from there.
library;

export 'src/installed_app.dart' show InstalledApp;
export 'src/open_installed_app.dart'
    if (dart.library.js_interop) 'src/open_installed_app_web.dart'
    show openInstalledApp;
export 'src/update_list.dart' show SignedUpdateList, UpdateFile, UpdateList;
