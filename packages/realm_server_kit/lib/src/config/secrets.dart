import 'dart:io';

/// Reads the secret [name] from the file that `<name>_FILE` points at, or else
/// from the variable [name] itself. Returns `null` if neither is set.
///
/// Throws a [StateError] if the file is missing or empty, so a broken secret
/// mount stops the server instead of falling back to a stale variable.
String? readSecret(Map<String, String> environment, String name) {
  final path = environment['${name}_FILE']?.trim() ?? '';
  if (path.isEmpty) {
    final value = environment[name]?.trim() ?? '';
    return value.isEmpty ? null : value;
  }
  final String value;
  try {
    value = File(path).readAsStringSync().trim();
  } on FileSystemException {
    throw StateError('${name}_FILE: cannot read $path.');
  }
  if (value.isEmpty) {
    throw StateError('${name}_FILE: $path is empty.');
  }
  return value;
}
