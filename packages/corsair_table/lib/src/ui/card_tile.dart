import 'package:corsair_core/corsair_core.dart';
import 'package:material_ui/material_ui.dart';

/// Maps a [CardColor] to a decorative banner accent color.
Color cardColorAccent(CardColor color, Brightness brightness) {
  final isDark = brightness == .dark;
  return switch (color) {
    .red => isDark ? const Color(0xFFEF5350) : const Color(0xFFC62828),
    .green => isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
    .blue => isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
    .purple => isDark ? const Color(0xFFAB47BC) : const Color(0xFF6A1B9A),
    .black => isDark ? const Color(0xFF90A4AE) : const Color(0xFF37474F),
    .yellow => isDark ? const Color(0xFFFFCA28) : const Color(0xFFF9A825),
  };
}

/// Short human-readable label for a [CardKeyword].
String cardKeywordLabel(CardKeyword keyword) => switch (keyword) {
  .rush => 'Rush',
  .blocker => 'Blocker',
  .doubleAttack => '2x Attack',
  .banish => 'Banish',
  .evasive => 'Evasive',
  .steadfast => 'Steadfast',
};

/// Self-contained board or hand card tile rendered directly from
/// [CardDefinition] and [CardInstance].
class BoardCardTile extends StatelessWidget {
  /// Creates a [BoardCardTile].
  const BoardCardTile({
    required this.definition,
    required this.resourceLabel,
    this.instance,
    this.effectivePower,
    this.effectiveCost,
    this.grantedKeywords = const {},
    this.compact = false,
    this.selected = false,
    this.highlighted = false,
    this.inBattle = false,
    this.onTap,
    this.onInspect,
    super.key,
  });

  /// Metadata for the card printing.
  final CardDefinition definition;

  /// Runtime display label for attachable resource tokens (e.g. `Energy`).
  final String resourceLabel;

  /// Live match card instance, if rendered in play or hand.
  final CardInstance? instance;

  /// Effective combat power when in play (defaults to base printed power).
  final int? effectivePower;

  /// Effective play cost when in hand (defaults to base printed cost).
  final int? effectiveCost;

  /// Temporary keywords dynamically granted by active modifiers.
  ///
  /// Keywords already printed on [definition] are not duplicated as granted
  /// badges.
  final Set<CardKeyword> grantedKeywords;

  /// Whether to use compact dimensions for narrow viewports.
  final bool compact;

  /// Whether this tile is currently selected by the user.
  final bool selected;

  /// Whether this tile is a legal target or highlighted option.
  final bool highlighted;

  /// Whether this card is currently participating in an active battle.
  final bool inBattle;

  /// Invoked when the tile is tapped.
  final VoidCallback? onTap;

  /// Invoked on long-press or inspect action to open the Card Inspector.
  final VoidCallback? onInspect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rested = instance?.rested ?? false;
    final attachedEnergy = instance?.attachedEnergy ?? 0;
    final power = effectivePower ?? definition.power;
    final cost = effectiveCost ?? definition.cost;
    final uniqueGranted = [
      for (final keyword in grantedKeywords)
        if (!definition.keywords.contains(keyword)) keyword,
    ];
    final hasPrintedAndGranted =
        definition.keywords.isNotEmpty && uniqueGranted.isNotEmpty;
    final width = compact ? 92.0 : 114.0;
    final height = compact ? 114.0 : 136.0;

    final borderColor = selected
        ? scheme.primary
        : inBattle
        ? scheme.error
        : highlighted
        ? scheme.tertiary
        : scheme.outlineVariant;
    final borderWidth = (selected || inBattle || highlighted) ? 2.5 : 1.0;
    final backgroundColor = selected
        ? scheme.primaryContainer
        : rested
        ? scheme.surfaceContainerHighest
        : scheme.surfaceContainerHigh;
    final foregroundColor = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurface;

    final semanticsParts = <String>[
      definition.name,
      definition.type.name,
      if (cost != null) 'cost $cost',
      if (power != null) 'power $power',
      if (attachedEnergy > 0) '+$attachedEnergy $resourceLabel',
      for (final keyword in uniqueGranted)
        'granted ${cardKeywordLabel(keyword)}',
      if (rested) 'rested',
    ];

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: onTap != null,
      label: semanticsParts.join(', '),
      child: AnimatedRotation(
        turns: rested ? 0.25 : 0.0,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: width,
          height: height,
          child: Material(
            color: backgroundColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: borderColor, width: borderWidth),
            ),
            clipBehavior: .antiAlias,
            child: InkWell(
              onTap: onTap,
              onLongPress: onInspect,
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  _ColorStrip(
                    colors: definition.colors,
                    brightness: theme.brightness,
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(compact ? 4 : 6),
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Row(
                            children: [
                              if (definition.type == .leader)
                                _StatPill(
                                  label: 'L${definition.life ?? 0}',
                                  background: scheme.secondaryContainer,
                                  foreground: scheme.onSecondaryContainer,
                                )
                              else if (cost != null)
                                _StatPill(
                                  label: '$cost',
                                  background: scheme.secondaryContainer,
                                  foreground: scheme.onSecondaryContainer,
                                ),
                              const Spacer(),
                              if (definition.counter > 0)
                                _StatPill(
                                  label: '+${definition.counter ~/ 1000}k',
                                  background: scheme.tertiaryContainer,
                                  foreground: scheme.onTertiaryContainer,
                                )
                              else if (rested)
                                _StatPill(
                                  label: 'RST',
                                  background: scheme.surfaceContainerLow,
                                  foreground: scheme.onSurfaceVariant,
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            definition.name,
                            maxLines: hasPrintedAndGranted ? 1 : 2,
                            overflow: .ellipsis,
                            style:
                                (compact
                                        ? theme.textTheme.labelSmall
                                        : theme.textTheme.labelMedium)
                                    ?.copyWith(
                                      color: foregroundColor,
                                      fontWeight: .w600,
                                      height: 1.15,
                                    ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            definition.id,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: selected
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurfaceVariant,
                              fontSize: compact ? 9 : 10,
                            ),
                          ),
                          if (definition.keywords.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              definition.keywords
                                  .map(cardKeywordLabel)
                                  .join(' · '),
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: selected
                                    ? scheme.onPrimaryContainer
                                    : scheme.primary,
                                fontWeight: .w600,
                                fontSize: compact ? 9 : 10,
                              ),
                            ),
                          ],
                          if (uniqueGranted.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            SingleChildScrollView(
                              scrollDirection: .horizontal,
                              child: Row(
                                spacing: 3,
                                children: [
                                  for (final keyword in uniqueGranted)
                                    DecoratedBox(
                                      key: ValueKey(
                                        'corsair_granted_keyword_'
                                        '${keyword.name}',
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? scheme.surface.withValues(
                                                alpha: 0.92,
                                              )
                                            : scheme.tertiaryContainer,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: scheme.tertiary,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: compact ? 3 : 4,
                                          vertical: 0.5,
                                        ),
                                        child: Text(
                                          '+${cardKeywordLabel(keyword)}',
                                          maxLines: 1,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: selected
                                                    ? scheme.onSurface
                                                    : scheme
                                                          .onTertiaryContainer,
                                                fontWeight: .w700,
                                                fontSize: compact ? 8 : 9,
                                                height: 1.1,
                                              ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          const Spacer(),
                          Row(
                            children: [
                              if (power != null)
                                Flexible(
                                  child: Text(
                                    '$power',
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: foregroundColor,
                                          fontWeight: .w700,
                                        ),
                                  ),
                                )
                              else
                                Flexible(
                                  child: Text(
                                    definition.type.name.toUpperCase(),
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontSize: 9,
                                    ),
                                  ),
                                ),
                              if (attachedEnergy > 0) ...[
                                const SizedBox(width: 4),
                                _StatPill(
                                  label: '+$attachedEnergy',
                                  background: scheme.primary,
                                  foreground: scheme.onPrimary,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Decorative face-down card back tile for hidden hands and face-down Life.
class CardBackTile extends StatelessWidget {
  /// Creates a [CardBackTile].
  const CardBackTile({
    this.width = 24,
    this.height = 34,
    this.label,
    super.key,
  });

  /// Tile width.
  final double width;

  /// Tile height.
  final double height;

  /// Optional centered short label (e.g. count or icon text).
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: scheme.outline),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: Text(
              label ?? '◆',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSecondaryContainer,
                fontWeight: .w700,
                fontSize: 10,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorStrip extends StatelessWidget {
  const _ColorStrip({required this.colors, required this.brightness});

  final Set<CardColor> colors;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 5,
    child: Row(
      children: [
        for (final color in colors)
          Expanded(
            child: ColoredBox(color: cardColorAccent(color, brightness)),
          ),
      ],
    ),
  );
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foreground, fontWeight: .w700, fontSize: 10),
      ),
    ),
  );
}
