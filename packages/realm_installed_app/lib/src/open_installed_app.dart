import 'dart:io';

import 'installed_app.dart';
import 'installed_app_folder.dart';

/// The app that runs, or `null` if no launcher installed it, such as while
/// somebody works on it.
///
/// [program] is the name of its file without `.exe`. Without an [updateKey], it
/// never updates. See `UpdateList`.
InstalledApp? openInstalledApp({
  required String program,
  required String updateKey,
}) => Platform.isWindows
    ? InstalledAppFolder.of(
        File(Platform.resolvedExecutable),
        program: program,
        updateKey: updateKey,
      )
    : null;
