import 'dart:ui' show Color;

/// A dark, a middle, and a bright tone of one power.
typedef PowerColors = (Color deep, Color body, Color light);

/// The powers after which something at the table can look. The names are kept on
/// the device and sent to others, so they stay as they are.
enum Power {
  fire('Fire', (Color(0xFFD01A0A), Color(0xFFFF6A14), Color(0xFFFFD04A))),
  magma('Magma', (Color(0xFF5A0F08), Color(0xFFE8380C), Color(0xFFFFB02E))),
  lightning('Lightning', (
    Color(0xFF2B6BFF),
    Color(0xFFFFE23A),
    Color(0xFFFFFFFF),
  )),
  ice('Ice', (Color(0xFF2C86D8), Color(0xFF8FDBFF), Color(0xFFF2FCFF))),
  smoke('Smoke', (Color(0xFF6E7684), Color(0xFFB9C0CC), Color(0xFFF1F4F8))),
  sand('Sand', (Color(0xFF9A6A2A), Color(0xFFE0AE5C), Color(0xFFFFE9B4))),
  water('Water', (Color(0xFF0B4FB8), Color(0xFF2C9BF0), Color(0xFFCDF3FF))),
  darkness('Darkness', (
    Color(0xFF7A2BE0),
    Color(0xFF12071F),
    Color(0xFFC79BFF),
  )),
  poison('Poison', (Color(0xFF5B1488), Color(0xFFA838D8), Color(0xFFF0A8FF)));

  new(this.label, this.colors);

  final String label;

  /// The colors that it has by itself.
  final PowerColors colors;
}
