import 'dart:io';

/// Saves [bytes] as [name] in [folder], or as `name (1)` and so on if there is
/// such a file already. Returns whether it worked.
bool saveInFolder(
  Directory folder, {
  required String name,
  required List<int> bytes,
}) {
  final dot = name.lastIndexOf('.');
  final (start, end) = dot > 0
      ? (name.substring(0, dot), name.substring(dot))
      : (name, '');
  try {
    var file = File('${folder.path}/$name');
    for (var i = 1; file.existsSync(); i++) {
      file = File('${folder.path}/$start ($i)$end');
    }
    file.writeAsBytesSync(bytes);
    return true;
  } on FileSystemException {
    return false;
  }
}
