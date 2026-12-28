import 'dart:typed_data';

export 'open_card_picture_store.dart'
    if (dart.library.js_interop) 'open_card_picture_store_web.dart';

/// Where the player's own pictures for cards are, apart from those that come
/// with the cards. Each is known by the number of its card, such as `EX01-001`.
abstract interface class CardPictureStore {
  /// The numbers of the cards with an own picture, and which version of it that
  /// is. A picture that has changed has another version.
  Future<Map<String, int>> list();

  /// The picture for [number], or `null` if it is gone.
  Future<Uint8List?> read(String number);

  /// Keeps [bytes] for [number] instead of what was there. Returns `false` if
  /// the device has no room.
  Future<bool> write(String number, Uint8List bytes);

  /// Deletes the picture for [number].
  Future<void> remove(String number);

  /// Shows the folder with the pictures, or `null` where nobody can see it.
  Future<void> Function()? get openFolder;
}

/// What can be the number of a card in the name of a file.
final cardNumberPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$');

/// Forgets everything with the app. For tests, and for systems on which nothing
/// can be kept.
final class MemoryCardPictureStore implements CardPictureStore {
  final Map<String, Uint8List> pictures = {};

  /// Whether [write] refuses, as on a device that is full.
  bool isFull = false;

  @override
  Future<Map<String, int>> list() async => {
    for (final MapEntry(key: number, value: bytes) in pictures.entries)
      number: identityHashCode(bytes),
  };

  @override
  Future<Uint8List?> read(String number) async => pictures[number];

  @override
  Future<bool> write(String number, Uint8List bytes) async {
    if (isFull) return false;
    pictures[number] = bytes;
    return true;
  }

  @override
  Future<void> remove(String number) async => pictures.remove(number);

  @override
  Future<void> Function()? get openFolder => null;
}
