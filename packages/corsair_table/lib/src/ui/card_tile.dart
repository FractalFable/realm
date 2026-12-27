import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'ability_labels.dart';
import 'card_art.dart';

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
String cardKeywordLabel(CardKeyword keyword, GameWords words) =>
    keyword == .doubleAttack && !words.keywordNames.containsKey(keyword)
    ? '2x Attack'
    : words.keyword(keyword);

/// What the player can do with a highlighted card. Shown as a sign and a word,
/// so that nobody has to tell it from the color of the border alone.
enum CardCue {
  play('Play', RealmIcons.play, 'playable'),
  counter('Counter', RealmIcons.shieldCheck, 'can defend'),
  attack('Ready', RealmIcons.sword, 'can attack'),
  target('Target', RealmIcons.crosshair, 'legal target'),
  block('Block', RealmIcons.shield, 'can block'),
  charge('Attach', RealmIcons.lightning, 'can take a token'),
  chosen('Chosen', RealmIcons.check);

  const CardCue(this.label, this.icon, [this.semantics]);

  /// The word and the sign on the card, and what screen readers say.
  final String label;
  final IconData icon;
  final String? semantics;
}

/// Self-contained board or hand card tile rendered directly from
/// [CardDefinition] and [CardInstance].
class BoardCardTile extends StatelessWidget {
  /// Creates a [BoardCardTile].
  const BoardCardTile({
    required this.definition,
    required this.words,
    this.instance,
    this.effectivePower,
    this.effectiveCost,
    this._counter,
    this.grantedKeywords = const {},
    this.compact = false,
    this.width,
    this.inPlay = false,
    this.cue,
    this.artBuilder,
    this.selected = false,
    this.highlighted = false,
    this.inBattle = false,
    this.onTap,
    this.onInspect,
    super.key,
  });

  final int? _counter;

  /// What it adds as a Counter now (defaults to what is printed).
  int get counter => _counter ?? definition.counter;

  /// Metadata for the card printing.
  final CardDefinition definition;

  /// What the game calls its parts.
  final GameWords words;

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

  /// Draws the artwork where no [CardArtScope] is above, as in a dialog.
  final CardArtBuilder? artBuilder;

  /// How wide the upright card is, instead of the usual size.
  final double? width;

  /// Whether it lies on the table. What only counts in the hand, such as its
  /// counter, is left out there.
  final bool inPlay;

  /// What the player can do with it, while it is [highlighted].
  final CardCue? cue;

  /// How tall a card is for its width: that of a printed one, so that pictures
  /// of whole cards fit.
  static const ratio = 88 / 63;

  /// How tall a card is that is [width] wide.
  static double heightFor(double width) => (width * ratio).roundToDouble();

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
    final power = definition.type == .stage
        ? null
        : effectivePower ?? definition.power;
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
    final width = this.width ?? (compact ? 92.0 : 114.0);
    final height = heightFor(width);
    // The words grow with the card, which grows with the size of text.
    final scale = width < 70
        ? (width / 70).clamp(0.85, 1.0)
        : (width / 92).clamp(1.0, 2.4);
    final tight =
        hasPrintedAndGranted ||
        width < 88 && definition.keywords.length + uniqueGranted.length > 0;
    final cue = selected
        ? CardCue.chosen
        : highlighted
        ? this.cue
        : null;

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
      words.cardType(definition.type).toLowerCase(),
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
      if (attachedEnergy > 0) '+$attachedEnergy ${words.energy}',
      if (definition.type == .leader)
        '${words.life.toLowerCase()} ${definition.life ?? 0}',
      if (counter > 0) '${words.counter.toLowerCase()} $counter',
      if (hasTrigger) words.trigger.toLowerCase(),
      for (final keyword in definition.keywords)
        cardKeywordLabel(keyword, words),
      for (final keyword in uniqueGranted)
        'granted ${cardKeywordLabel(keyword, words)}',
      if (rested) 'rested',
      if (inBattle) 'in battle',
      ?cue?.semantics,
      definition.id,
    ];

    return Semantics(
      label: semanticsParts.join(', '),
      selected: selected ? true : null,
      child: _InSlot(
        rested: rested,
        child: SizedBox(
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(color: borderColor, blurRadius: borderWidth * 2),
              ],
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
                        child: MediaQuery(
                          data: MediaQuery.of(context)
                              .copyWith(textScaler: .linear(scale)),
                          child: _CardFace(
                            art: CardArt(card: definition, builder: artBuilder),
                            dimmed: rested,
                            cue: cue,
                            counterWord: words.counter,
                            children: [
                              Row(
                                mainAxisAlignment: .spaceBetween,
                                spacing: 2,
                                children: [
                                  if (definition.type == .leader)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_life_pill',
                                      ),
                                      label:
                                          '${words.life.characters.first}${definition.life ?? 0}',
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
                                  if (attachedEnergy > 0)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_energy_pill',
                                      ),
                                      icon: RealmIcons.lightning,
                                      label: '+$attachedEnergy',
                                      background: colors.brand,
                                      foreground: colors.onBrand,
                                    ),
                                  if (rested)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_rested_pill',
                                      ),
                                      icon: RealmIcons.moon,
                                      // The lean and the sign say it, too.
                                      label: width < 88 && attachedEnergy > 0
                                          ? ''
                                          : 'Rested',
                                      background: colors.surface,
                                      foreground: colors.inkSoft,
                                      borderColor: colors.lineStrong,
                                    )
                                  else if (!inPlay && counter > 0)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_counter_pill',
                                      ),
                                      label: _formatCounterPill(counter),
                                      background: colors.emberSoft,
                                      foreground: colors.onEmberSoft,
                                    )
                                  else if (!inPlay && hasTrigger)
                                    _StatPill(
                                      key: const ValueKey(
                                        'corsair_tile_trigger_pill',
                                      ),
                                      label: triggerBadgeLabel(words),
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
                              _Name(
                                definition.name,
                                maxLines: tight ? 1 : 2,
                                style: context.texts.tiny.copyWith(
                                  color: foregroundColor,
                                  fontWeight: .w600,
                                  fontSize: 11,
                                  height: 1.1,
                                ),
                              ),
                              if (definition.keywords.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  definition.keywords
                                      .map((k) => cardKeywordLabel(k, words))
                                      .join(' · '),
                                  maxLines: 1,
                                  overflow: .ellipsis,
                                  style: context.texts.tiny.copyWith(
                                    color: selected
                                        ? colors.onBrandSoft
                                        : colors.brand,
                                    fontWeight: .w600,
                                    fontSize: 9.5,
                                    height: 1.1,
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
                                              '+${cardKeywordLabel(keyword, words)}',
                                              maxLines: 1,
                                              style: context.texts.tiny
                                                  .copyWith(
                                                    color: selected
                                                        ? colors.ink
                                                        : colors.onEmberSoft,
                                                    fontWeight: .w700,
                                                    fontSize: 8.5,
                                                    height: 1.1,
                                                  ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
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
                                          fontSize: 15,
                                          flexibleLabel: true,
                                        ),
                                      )
                                    else
                                      Flexible(
                                        child: FittedBox(
                                          fit: .scaleDown,
                                          child: Text(
                                            '$power',
                                            maxLines: 1,
                                            style: context.texts.small.copyWith(
                                              fontSize: 17,
                                              height: 1.1,
                                              color: foregroundColor,
                                              fontWeight: .w700,
                                            ),
                                          ),
                                        ),
                                      )
                                  else
                                    Flexible(
                                      child: Text(
                                        words
                                            .cardType(definition.type)
                                            .toUpperCase(),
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

/// Leans a rested card to the side, and makes it a little smaller, so that it
/// stays inside its place. Lying on its side, nobody could read it.
class const _InSlot({required final bool rested, required final Widget child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return AnimatedRotation(
      turns: rested ? 7 / 360 : 0.0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: rested ? 0.855 : 1,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}

/// The artwork with the first of [children] on it, and the others below.
class const _CardFace({
  required final Widget art,
  required final CardCue? cue,

  /// Whether the card is rested, and its artwork steps back.
  required final bool dimmed,
  required final String counterWord,
  required final List<Widget> children,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          child: Stack(
            fit: .expand,
            children: [
              art,
              if (dimmed)
                ColoredBox(color: colors.ground.withValues(alpha: 0.45)),
              Positioned(
                top: 3,
                left: 3,
                right: 3,
                child: LayoutBuilder(
                  builder: (_, box) => FittedBox(
                    fit: .scaleDown,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: children.first,
                    ),
                  ),
                ),
              ),
              if (cue case final cue?)
                Positioned(
                  bottom: 3,
                  left: 3,
                  right: 3,
                  child: FittedBox(
                    fit: .scaleDown,
                    child: _StatPill(
                      key: const ValueKey('corsair_tile_cue'),
                      icon: cue.icon,
                      label: cue == .counter ? counterWord : cue.label,
                      background: cue == .chosen ? colors.brand : colors.ember,
                      foreground: cue == .chosen
                          ? colors.onBrand
                          : colors.ground,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 3, 4, 3),
          child: Column(
            crossAxisAlignment: .start,
            children: children.sublist(1),
          ),
        ),
      ],
    );
  }
}

/// A name, which gets smaller where it would break inside of a word.
class const _Name(
  final String name, {
  required final int maxLines,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => name.contains(' ')
      ? Text(name, maxLines: maxLines, overflow: .ellipsis, style: style)
      : FittedBox(
          fit: .scaleDown,
          child: Text(name, maxLines: 1, style: style),
        );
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
      // Without this, the boxes have no height, and nobody sees them.
      crossAxisAlignment: .stretch,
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
    this.icon,
    this.borderColor,
    this.flexibleLabel = false,
    this.fontSize = 11,
    super.key,
  });

  final String? prefix;
  final IconData? icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
  final bool flexibleLabel;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final style = context.texts.tiny.copyWith(
      color: foreground,
      fontWeight: .w700,
      fontSize: fontSize,
      height: 1.1,
    );
    final labelText = Text(
      label,
      maxLines: 1,
      overflow: .ellipsis,
      style: style,
    );
    final content = prefix == null && icon == null
        ? labelText
        : Row(
            mainAxisSize: .min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: MediaQuery.textScalerOf(context).scale(10),
                  color: foreground,
                ),
                const SizedBox(width: 2),
              ],
              if (prefix != null) Text(prefix!, style: style),
              labelText,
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
        child: flexibleLabel
            ? FittedBox(fit: .scaleDown, child: content)
            : content,
      ),
    );
  }
}
