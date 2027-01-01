import 'package:flutter/widgets.dart';

/// A dark, a full, and a pale tone.
typedef PowerTones = (Color deep, Color body, Color light);

/// A power that something can look and move like, such as the border of a card.
/// Each has its own colors. The names are kept on the device and sent to others,
/// so they stay as they are.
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
  poison('Poison', (Color(0xFF5B1488), Color(0xFFA838D8), Color(0xFFF0A8FF))),
  rubber('Rubber', (Color(0xFFD2232A), Color(0xFFF6BE94), Color(0xFFFFE6D2))),
  strings('Strings', (Color(0xFFE05FA8), Color(0xFFFFFFFF), Color(0xFFFFFFFF))),
  slash('Sword cuts', (
    Color(0xFF0C8F52),
    Color(0xFF35E08A),
    Color(0xFFE9FFF2),
  )),
  aura('Black lightning', (
    Color(0xFFE0102E),
    Color(0xFF17060C),
    Color(0xFFFF7A8A),
  )),
  quake('Quake', (Color(0xFF6FB6E8), Color(0xFFFFFFFF), Color(0xFFFFFFFF))),
  metal('Magnet', (Color(0xFF5B616C), Color(0xFFA9B0BC), Color(0xFFE8ECF2))),
  room('Room', (Color(0xFF1C7FD6), Color(0xFF6FD6FF), Color(0xFFE6FAFF))),
  petals('Petals', (Color(0xFFD94A92), Color(0xFFFF9CCB), Color(0xFFFFE3F0))),
  hearts('Hearts', (Color(0xFFD81B60), Color(0xFFFF5C9A), Color(0xFFFFD0E2))),
  music('Music', (Color(0xFFD8306C), Color(0xFFFFFFFF), Color(0xFFFFC2D8)));

  new(this.label, this.colors);

  final String label;

  /// The colors that it has by itself.
  final PowerTones colors;

  /// The dark around everything that is drawn.
  static const shade = Color(0xFF14060A);
  static const _white = Color(0xFFFFFFFF);

  /// The color that it is known by. The body of some is nearly black.
  Color get color => switch (this) {
    .darkness || .aura => colors.$1,
    .strings || .quake || .music => colors.$1,
    _ => colors.$2,
  };

  /// Its tones when the player chose the color [body], which shines [light].
  PowerTones tonesOf(Color body, Color light) => switch (this) {
    .darkness || .aura => (body, shade, light),
    .strings || .quake || .music => (body, _white, light),
    _ => (Color.lerp(body, shade, 0.4)!, body, light),
  };
}
