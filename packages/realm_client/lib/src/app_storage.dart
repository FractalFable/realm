/// Texts of one app that stay on this device after the app closes.
///
/// Realm's apps can share an address, and with it the storage of the browser,
/// so each opens its own part of it with `openAppStorage`.
abstract interface class AppStorage {
  /// The text under [name], or `null`.
  String? read(String name);

  /// Keeps [text] under [name]. Returns `false`, and keeps what was
  /// there before, if the device has no room for it.
  bool write(String name, String text);

  /// Forgets the text under [name].
  void remove(String name);
}

/// Forgets everything with the app. For tests, and for systems on which
/// nothing can be kept.
final class MemoryAppStorage implements AppStorage {
  /// What is kept.
  final Map<String, String> texts = {};

  /// Whether [write] refuses, as on a device that is full.
  bool isFull = false;

  @override
  String? read(String name) => texts[name];

  @override
  bool write(String name, String text) {
    if (isFull) {
      return false;
    }
    texts[name] = text;
    return true;
  }

  @override
  void remove(String name) => texts.remove(name);
}
