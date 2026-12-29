import 'dart:typed_data';

/// A file that the person has chosen on their device.
class const PickedFile({
  /// Its name, after the folders that lead to it if a whole folder was chosen.
  required final String path,

  /// What is in it, or `null` if nobody asked for it or it cannot be read.
  required final Uint8List? bytes,

  required final DateTime modified,

  /// Whether it was not read because there was no room for it.
  final bool isTooLarge = false,
});
