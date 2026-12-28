/// What a person sets on one device and nobody else may read, such as their own
/// key for an outside service. None of it goes to the server.
abstract interface class PrivateSettings {
  /// The text under [name]. `null` if there is none that can be read now.
  Future<String?> read(String name);

  /// Keeps [text] under [name]. Returns whether it is still there after the
  /// page has closed.
  Future<bool> write(String name, String text);

  /// Forgets the text under [name].
  void remove(String name);
}

/// Forgets everything with the page. For tests, and for a demo.
final class InMemoryPrivateSettings implements PrivateSettings {
  final Map<String, String> _texts = {};

  @override
  Future<String?> read(String name) async => _texts[name];

  @override
  Future<bool> write(String name, String text) async {
    _texts[name] = text;
    return false;
  }

  @override
  void remove(String name) => _texts.remove(name);
}
