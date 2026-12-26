import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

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

  /// A card that does nothing is only read.
  Widget _pressable(Widget child) => onTap == null && onInspect == null
      ? ExcludeSemantics(child: child)
      : RealmPressable(
          onPressed: onTap,
          onLongPress: onInspect,
          isButton: onTap != null,
          corners: BorderRadius.circular(10),
          child: ExcludeSemantics(child: child),
        );

  /// One thing for screen readers: what the card is, and what a tap does.
  @override
  Widget build(BuildContext context) => MergeSemantics(child: _card(context));

  Widget _card(BuildContext context) {
    final colors = context.colors;
    final rested = instance?.rested ?? false;
    final attachedEnergy = instance?.attachedEnergy ?? 0;
    final power = effectivePower ?? definition.power;
    final cost = effectiveCost ?? definition.cost;
    final costModified =
        cost != null && definition.cost != null && cost != definition.cost;
    final powerModified =
        power != null && definition.power != null && power != definition.power;
    final hasTrigger =
        definition.triggerText.isNotEmpty ||
        definition.abilities.any((a) => a.trigger == .lifeTrigger);
    final uniqueGranted = [
      for (final keyword in grantedKeywords)
        if (!definition.keywords.contains(keyword)) keyword,
    ];
    final hasPrintedAndGranted =
        definition.keywords.isNotEmpty && uniqueGranted.isNotEmpty;
    final width = compact ? 92.0 : 114.0;
    final height = compact ? 114.0 : 136.0;

    final borderColor = selected
        ? colors.brand
        : inBattle
        ? colors.danger
        : highlighted
        ? colors.ember
        : colors.line;
    final borderWidth = (selected || inBattle || highlighted) ? 2.5 : 1.0;
    final backgroundColor = selected
        ? colors.brandSoft
        : rested
        ? colors.sunken
        : colors.raised;
    final foregroundColor = selected ? colors.onBrandSoft : colors.ink;

    final semanticsParts = <String>[
      definition.name,
      definition.type.name,
      if (cost != null)
        if (costModified)
          'cost $cost (base ${definition.cost})'
        else
          'cost $cost',
      if (power != null)
        if (powerModified)
          'power $power (base ${definition.power})'
        else
          'power $power',
      if (attachedEnergy > 0) '+$attachedEnergy $resourceLabel',
      if (definition.type == .leader) 'life ${definition.life ?? 0}',
      if (definition.counter > 0) 'counter ${definition.counter}',
      if (hasTrigger) 'trigger',
      for (final keyword in definition.keywords) cardKeywordLabel(keyword),
      for (final keyword in uniqueGranted)
        'granted ${cardKeywordLabel(keyword)}',
      if (rested) 'rested',
      if (inBattle) 'in battle',
      definition.id,
    ];

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: semanticsParts.join(', '),
      selected: selected ? true : null,
      child: AnimatedRotation(
        turns: rested ? 0.25 : 0.0,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(10),
            ),
            child: DecoratedBox(
              position: .foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor, width: borderWidth),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _pressable(
                  Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      _ColorStrip(
                        colors: definition.colors,
                        brightness: RealmStyle.of(context).brightness,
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
                                      key: const ValueKey(
                                        'corsair_tile_life_pill',
                                      ),
                                      label: 'L${definition.life ?? 0}',
                                      background: colors.leafSoft,
                                      foreground: colors.onLeafSoft,
                                    )
                                  else if (cost != null)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_cost_pill',
                                      ),
                                      prefix: !costModified
                                          ? null
                                          : (cost < definition.cost!
                                                ? '↓'
                                                : '↑'),
                                      label: '$cost',
                                      background: !costModified
                                          ? (selected || rested
                                                ? colors.surface
                                                : colors.sunken)
                                          : (cost < definition.cost!
                                                ? colors.leafSoft
                                                : colors.emberSoft),
                                      foreground: !costModified
                                          ? colors.ink
                                          : (cost < definition.cost!
                                                ? colors.onLeafSoft
                                                : colors.onEmberSoft),
                                      borderColor: !costModified
                                          ? null
                                          : (cost < definition.cost!
                                                ? colors.leaf
                                                : colors.ember),
                                    ),
                                  const Spacer(),
                                  if (rested)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_rested_pill',
                                      ),
                                      label: 'RST',
                                      background: colors.surface,
                                      foreground: colors.inkSoft,
                                      borderColor: colors.lineStrong,
                                    )
                                  else if (definition.counter > 0)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_counter_pill',
                                      ),
                                      label: _formatCounterPill(
                                        definition.counter,
                                      ),
                                      background: colors.emberSoft,
                                      foreground: colors.onEmberSoft,
                                    )
                                  else if (hasTrigger)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_trigger_pill',
                                      ),
                                      label: 'TRG',
                                      background: selected
                                          ? colors.surface
                                          : colors.brandSoft,
                                      foreground: selected
                                          ? colors.ink
                                          : colors.onBrandSoft,
                                      borderColor: colors.brand,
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
                                            ? context.texts.tiny
                                            : context.texts.small)
                                        .copyWith(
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
                                style: context.texts.tiny.copyWith(
                                  color: selected
                                      ? colors.onBrandSoft
                                      : colors.inkSoft,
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
                                  style: context.texts.tiny.copyWith(
                                    color: selected
                                        ? colors.onBrandSoft
                                        : colors.brand,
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
                                                ? colors.ground.withValues(
                                                    alpha: 0.92,
                                                  )
                                                : colors.emberSoft,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(
                                              color: colors.ember,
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
                                              style: context.texts.tiny
                                                  .copyWith(
                                                    color: selected
                                                        ? colors.ink
                                                        : colors.onEmberSoft,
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
                                    if (powerModified)
                                      Flexible(
                                        child: _StatPill(
                                          key: const ValueKey(
                                            'corsair_tile_power_pill',
                                          ),
                                          prefix: power > definition.power!
                                              ? '↑'
                                              : '↓',
                                          label: '$power',
                                          background: power > definition.power!
                                              ? colors.leafSoft
                                              : colors.dangerSoft,
                                          foreground: power > definition.power!
                                              ? colors.onLeafSoft
                                              : colors.onDangerSoft,
                                          borderColor: power > definition.power!
                                              ? colors.leaf
                                              : colors.danger,
                                          flexibleLabel: true,
                                        ),
                                      )
                                    else
                                      Flexible(
                                        child: Text(
                                          '$power',
                                          maxLines: 1,
                                          overflow: .ellipsis,
                                          style: context.texts.small.copyWith(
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
                                        style: context.texts.tiny.copyWith(
                                          color: selected
                                              ? colors.onBrandSoft
                                              : colors.inkSoft,
                                          fontSize: 9,
                                        ),
                                      ),
                                    ),
                                  if (attachedEnergy > 0) ...[
                                    const SizedBox(width: 4),
                                    _StatPill(
                                      label: '+$attachedEnergy',
                                      background: colors.brand,
                                      foreground: colors.onBrand,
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
    final colors = context.colors;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.leafSoft,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: colors.lineStrong),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: Text(
              label ?? '◆',
              style: context.texts.tiny.copyWith(
                color: colors.onLeafSoft,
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

String _formatCounterPill(int counter) =>
    counter % 1000 == 0 ? '+${counter ~/ 1000}k' : '+$counter';

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.background,
    required this.foreground,
    this.prefix,
    this.borderColor,
    this.flexibleLabel = false,
    super.key,
  });

  final String? prefix;
  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
  final bool flexibleLabel;

  @override
  Widget build(BuildContext context) {
    final style = context.texts.tiny.copyWith(
      color: foreground,
      fontWeight: .w700,
      fontSize: 10,
      height: 1.1,
    );
    final labelText = Text(
      label,
      maxLines: 1,
      overflow: .ellipsis,
      style: style,
    );
    final content = prefix == null
        ? labelText
        : Row(
            mainAxisSize: .min,
            children: [
              Text(prefix!, style: style),
              if (flexibleLabel) Flexible(child: labelText) else labelText,
            ],
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: content,
      ),
    );
  }
}
