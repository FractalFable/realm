import 'app_storage.dart';

/// Texts of one app that can be too long for its [AppStorage]: a browser has
/// room for a few megabytes there.
abstract interface class LongTexts {
  /// The text under [name], or `null`.
  Future<String?> read(String name);

  /// Keeps [text] under [name]. Returns `false`, and keeps what was there
  /// before, if the device has no room for it.
  Future<bool> write(String name, String text);

  /// Forgets the text under [name].
  Future<void> remove(String name);
}

/// Keeps them in [_storage], among the other texts.
final class const StoredLongTexts(final AppStorage _storage)
    implements LongTexts {
  @override
  Future<String?> read(String name) async => _storage.read(name);

  @override
  Future<bool> write(String name, String text) async =>
      _storage.write(name, text);

  @override
  Future<void> remove(String name) async => _storage.remove(name);
}
