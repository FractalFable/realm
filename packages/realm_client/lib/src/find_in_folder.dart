import 'dart:convert';
import 'dart:io';

import 'text_file.dart';

/// The files in [folder] whose name begins with [start] and ends with [end],
/// the last by name first, and at most [max] of them.
List<TextFile> findInFolder(
  Directory folder, {
  required String start,
  required String end,
  int max = 5,
}) {
  try {
    final names = [
      for (final entry in folder.listSync().whereType<File>())
        if (entry.uri.pathSegments.last case final name
            when name.startsWith(start) && name.endsWith(end))
          name,
    ]..sort((a, b) => b.compareTo(a));
    return [
      for (final name in names.take(max))
        TextFile(name: name, text: _read(File('${folder.path}/$name'))),
    ];
  } on FileSystemException {
    return const [];
  }
}

String? _read(File file) {
  try {
    return utf8.decode(file.readAsBytesSync());
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}
