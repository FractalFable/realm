import 'dart:io';

import 'find_in_folder.dart';
import 'text_file.dart';

/// Whether [pickTextFile] can ask the person for a file. Where it cannot, there
/// is [findDownloads].
const bool canPickTextFile = false;

/// Only a browser has a window for this. Gives `null`.
Future<TextFile?> pickTextFile({String accept = ''}) => Future.value();

/// The newest files in the downloads of this Windows computer whose name begins
/// with [start] and ends with [end], if names with a date in them sort them.
List<TextFile> findDownloads({required String start, required String end}) =>
    switch (Platform.environment['USERPROFILE']) {
      final home? when Platform.isWindows => findInFolder(
        Directory('$home/Downloads'),
        start: start,
        end: end,
      ),
      _ => const [],
    };
