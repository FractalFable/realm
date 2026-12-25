import 'one_line.dart';

/// The most characters that the name of a venue can have.
const maxVenueNameLength = 60;

/// The most characters that a venue's tagline can have.
const maxTaglineLength = 100;

/// The most bytes that a logo can have.
const maxLogoBytes = 256 * 1024;

/// The most pixels that a logo can have on its longer side.
const maxLogoSide = 512;

/// [input] as it is stored as the venue's name, or `null` if it is too long,
/// looks blank, or has characters that nobody sees.
String? normalizeVenueName(String input) =>
    normalizeLine(input, maxLength: maxVenueNameLength);

/// [input] as it is stored as the venue's tagline, or `null` for the same
/// reasons as a name. A venue without a tagline has none, not an empty one.
String? normalizeTagline(String input) =>
    normalizeLine(input, maxLength: maxTaglineLength);

/// Whether a venue can have the color [argb]: one that nothing shines through.
bool isVenueColor(int argb) => argb >= 0xFF000000 && argb <= 0xFFFFFFFF;

/// Reads a web color such as `#6B2D5C`, also without the `#`, as an opaque ARGB
/// number. `null` if it is none.
int? parseVenueColor(String input) =>
    switch (_webColor.firstMatch(input.trim())) {
      null => null,
      final match => 0xFF000000 | int.parse(match[1]!, radix: 16),
    };

/// The web color of [argb], such as `#6B2D5C`.
String formatVenueColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

final _webColor = RegExp(r'^#?([0-9a-fA-F]{6})$');
