import 'dart:math';

final RegExp _blobId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// Whether [id] can name a vault or a note on the server: a UUID in lower case.
bool isBlobId(String id) => id.length == 36 && _blobId.hasMatch(id);

/// A new random id for a vault or a note.
///
/// The server sees it, so it must never come from a title or anything else that
/// the person wrote.
String newBlobId([Random? random]) {
  final source = random ?? Random.secure();
  final bytes = [for (var i = 0; i < 16; i++) source.nextInt(256)];
  bytes[6] = bytes[6] & 0x0f | 0x40; // Version 4: random.
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
  return [
    for (final (from, to) in const [(0, 4), (4, 6), (6, 8), (8, 10), (10, 16)])
      hex.sublist(from, to).join(),
  ].join('-');
}
