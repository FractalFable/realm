import 'package:material_ui/material_ui.dart';

/// Deterministic emblem badge derived from a player's [avatarSeed] and styled
/// exclusively from the active `RealmTheme` [ColorScheme].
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
    Icons.sailing_outlined,
    Icons.explore_outlined,
    Icons.anchor_outlined,
    Icons.shield_outlined,
    Icons.auto_awesome_outlined,
    Icons.bolt_outlined,
    Icons.stars_outlined,
    Icons.navigation_outlined,
  ];

  /// Non-negative integer selecting the emblem icon and container tone.
  final int avatarSeed;

  /// Diameter of the circular badge in logical pixels.
  final double size;

  /// Optional semantic label describing the badge.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final normalized = avatarSeed.abs();
    final icon = _icons[normalized % _icons.length];
    final (background, foreground) = switch (normalized % 3) {
      0 => (scheme.primaryContainer, scheme.onPrimaryContainer),
      1 => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      _ => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    };

    return Semantics(
      label: semanticsLabel ?? 'Player avatar badge seed $avatarSeed',
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            shape: .circle,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Center(
            child: Icon(icon, color: foreground, size: size * 0.52),
          ),
        ),
      ),
    );
  }
}
