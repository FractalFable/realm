import 'package:meta/meta.dart';

/// A key for an outside service that needs more than one text, such as an
/// account number and a password. It is saved as one text:
/// `<name>:<part>:<part>`, with each part percent-encoded.
@immutable
class ServiceKey(
  /// The service, such as `example`. Also says how many [parts] there are.
  final String name,
  List<String> parts,
) {
  this {
    if (!_name.hasMatch(name)) {
      throw ArgumentError('Expected lower-case letters and dashes.', 'name');
    }
    if (parts.isEmpty || parts.any((part) => part.trim().isEmpty)) {
      // Without the value, which is secret.
      throw ArgumentError('Expected a text in every part.', 'parts');
    }
  }

  /// Reads what [encode] wrote. Returns `null` for anything else.
  static ServiceKey? tryParse(String text) {
    final [name, ...parts] = text.trim().split(':');
    try {
      return ServiceKey(name, parts.map(Uri.decodeComponent).toList());
      // `Uri` and the constructor report bad data this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }

  static final RegExp _name = RegExp(r'^[a-z][a-z-]*$');

  /// The texts, without the space that copying adds around them.
  final List<String> parts = List.unmodifiable(parts.map((p) => p.trim()));

  /// One line of printable ASCII, as `normalizeApiKey` wants it.
  String encode() => [name, ...parts.map(Uri.encodeComponent)].join(':');

  /// Only the name, so that no log has a secret in it.
  @override
  String toString() => 'ServiceKey($name)';
}
