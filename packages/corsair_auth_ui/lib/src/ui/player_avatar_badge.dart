import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Deterministic emblem badge derived from a player's [avatarSeed] and styled
/// exclusively from the active `RealmTheme` [RealmColors].
class PlayerAvatarBadge extends StatelessWidget {
  /// Creates an avatar badge for [avatarSeed].
  const PlayerAvatarBadge({
    required this.avatarSeed,
    super.key,
    this.size = 56,
    this.semanticsLabel,
  });

  /// Preset seeds offered in the profile avatar picker.
  static const List<int> presetSeeds = [1, 2, 3, 4, 5, 6];

  static const List<IconData> _icons = [
    RealmIcons.sailboat,
    RealmIcons.compass,
    RealmIcons.anchor,
    RealmIcons.shield,
    RealmIcons.magicWand,
    RealmIcons.lightning,
    RealmIcons.spark,
    RealmIcons.navigationArrow,
  ];

  /// Non-negative integer selecting the emblem icon and container tone.
  final int avatarSeed;

  /// Diameter of the circular badge in logical pixels.
  final double size;

  /// Optional semantic label describing the badge.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final normalized = avatarSeed.abs();
    final icon = _icons[normalized % _icons.length];
    final (background, foreground) = switch (normalized % 3) {
      0 => (colors.brandSoft, colors.onBrandSoft),
      1 => (colors.leafSoft, colors.onLeafSoft),
      _ => (colors.emberSoft, colors.onEmberSoft),
    };

    return Semantics(
      label: semanticsLabel ?? 'Player avatar badge seed $avatarSeed',
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            shape: .circle,
            border: Border.all(color: colors.line),
          ),
          child: Center(
            child: Icon(icon, color: foreground, size: size * 0.52),
          ),
        ),
      ),
    );
  }
}
