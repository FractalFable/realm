import 'dart:math';

import 'package:meta/meta.dart';

/// The four characters that a guest types to show that they are in the venue,
/// where staff have written them on a board.
///
/// It is short, so it only helps together with a limit on wrong tries.
@immutable
class VenueCode(final String value) {
  this {
    if (!_pattern.hasMatch(value)) {
      throw ArgumentError(
        'Expected $length digits and capital letters.',
        'venueCode',
      );
    }
  }

  /// A new code, which is never the same as [other].
  factory VenueCode.random({VenueCode? other}) {
    final random = Random.secure();
    while (true) {
      final code = VenueCode(
        String.fromCharCodes([
          for (var i = 0; i < length; i++)
            _alphabet.codeUnitAt(random.nextInt(_alphabet.length)),
        ]),
      );
      if (code != other) {
        return code;
      }
    }
  }

  /// Decodes and validates a [VenueCode] from a JSON string.
  factory VenueCode.fromJson(Object? json) => switch (json) {
    final String value => VenueCode(value),
    _ => throw ArgumentError('Expected a string.', 'venueCode'),
  };

  /// Reads what a guest has typed, or returns `null` if it cannot be a code.
  /// Small letters and spaces are fine.
  static VenueCode? tryParse(String input) {
    final text = input.replaceAll(RegExp(r'\s'), '').toUpperCase();
    return _pattern.hasMatch(text) ? VenueCode(text) : null;
  }

  /// How many characters a code has.
  static const length = 4;

  /// Without characters that look alike in handwriting, such as 0 and O, and
  /// without A, E, I, O and U, so that codes rarely spell words.
  static const _alphabet = '23456789CDFGHJKMNPQRTVWXY';
  static final RegExp _pattern = RegExp('^[$_alphabet]{$length}\$');

  /// Serializes this code as a string.
  String toJson() => value;

  @override
  bool operator ==(Object other) => other is VenueCode && other.value == value;

  @override
  int get hashCode => value.hashCode;
}
