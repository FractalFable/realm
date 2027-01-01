import 'device_folders.dart';
import 'find_in_folder.dart';
import 'text_file.dart';

/// The newest files in the downloads of this Windows computer or this Mac whose
/// name begins with [start] and ends with [end], if names with a date in them
/// sort them.
List<TextFile> findDownloads({required String start, required String end}) =>
    switch (downloadsFolder()) {
      final folder? => findInFolder(folder, start: start, end: end),
      null => const [],
    };
