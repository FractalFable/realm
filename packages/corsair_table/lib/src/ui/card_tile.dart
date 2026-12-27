import 'dart:math' as math;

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

/// What the player can do with a highlighted card: a sign on the card, and
/// words for screen readers.
enum CardCue {
  play(RealmIcons.play, 'playable'),
  counter(RealmIcons.shieldCheck, 'can defend'),
  attack(RealmIcons.sword, 'can attack'),
  target(RealmIcons.crosshair, 'legal target'),
  block(RealmIcons.shield, 'can block'),
  charge(RealmIcons.lightning, 'can take a token'),
  chosen(RealmIcons.check);

  const CardCue(this.icon, [this.semantics]);

  final IconData icon;
  final String? semantics;

  /// Whether the match waits for this choice. What can be done at any time of a
  /// turn has only a border, so that the pictures stay free.
  bool get isAsked => this != .play && this != .attack;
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
    this.place,
    this.highlighted = false,
    this.faded = false,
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

  /// Where it stands among several chosen cards, from 1: some effects place
  /// them in the order in which they were chosen.
  final int? place;

  /// Whether this tile is a legal target or highlighted option.
  final bool highlighted;

  /// Whether it steps back, because others are to be chosen from.
  final bool faded;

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
    final counterModified = !inPlay && counter != definition.counter;
    final hasTrigger =
        definition.triggerText.isNotEmpty ||
        definition.abilities.any((a) => a.trigger == .lifeTrigger);
    final uniqueGranted = [
      for (final keyword in grantedKeywords)
        if (!definition.keywords.contains(keyword)) keyword,
    ];
    final width = this.width ?? (compact ? 92.0 : 114.0);
    final height = heightFor(width);
    // The words grow with the card, which grows with the size of text.
    final scale = width < 70
        ? (width / 70).clamp(0.85, 1.0)
        : (width / 92).clamp(1.0, 2.4);
    final cue = selected
        ? CardCue.chosen
        : highlighted
        ? this.cue
        : null;

    final borderColor = selected
        ? colors.brand
        : inBattle
        ? colors.danger
        : !highlighted
        ? colors.line
        : (cue?.isAsked ?? false)
        ? colors.ember
        : colors.leaf;
    final borderWidth = (selected || inBattle || highlighted) ? 3.0 : 1.0;
    // In play, the number that counts is always in the same corner. A card in
    // the hand has only what differs from the printed one.
    final showsPower = power != null && (inPlay || powerModified);

    final semanticsParts = <String>[
      definition.nameWithId,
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
      if (place != null) 'chosen as number $place',
      ?cue?.semantics,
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
              color: colors.raised,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: borderColor,
                  blurRadius: borderWidth > 1 ? 10 : 2,
                  spreadRadius: borderWidth > 1 ? 1 : 0,
                ),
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
                  MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: .linear(scale)),
                    child: Stack(
                      fit: .expand,
                      children: [
                        CardArt(
                          card: definition,
                          builder: artBuilder,
                          fallback: DrawnCard(
                            definition: definition,
                            words: words,
                            counter: inPlay || counterModified ? 0 : counter,
                            hasTrigger: !inPlay && hasTrigger,
                            showsCost: !costModified,
                            showsPower: !showsPower,
                          ),
                        ),
                        if (faded || rested)
                          ColoredBox(
                            key: ValueKey(
                              'corsair_tile_${faded ? 'faded' : 'rested'}',
                            ),
                            color: colors.ground.withValues(
                              alpha: faded ? 0.5 : 0.25,
                            ),
                          ),
                        Positioned(
                          top: DrawnCard.inset,
                          left: DrawnCard.inset,
                          right: DrawnCard.inset,
                          child: _Changes(
                            left: [
                              if (costModified && definition.type != .leader)
                                _StatPill.changed(
                                  context,
                                  key: const ValueKey('corsair_tile_cost_pill'),
                                  value: cost,
                                  isUp: cost > definition.cost!,
                                  isGood: cost < definition.cost!,
                                )
                              else if (cost != null ||
                                  definition.type == .leader)
                                // The printed number stays free.
                                SizedBox(
                                  height: math.max(width * 0.16, 20 * scale),
                                ),
                              if (counterModified)
                                _StatPill(
                                  key: const ValueKey(
                                    'corsair_tile_changed_counter_pill',
                                  ),
                                  icon: RealmIcons.shieldCheck,
                                  label: _formatCounterPill(counter),
                                  background: colors.emberSoft,
                                  foreground: colors.onEmberSoft,
                                  borderColor: colors.ember,
                                ),
                              for (final keyword in uniqueGranted)
                                _StatPill(
                                  key: ValueKey(
                                    'corsair_granted_keyword_${keyword.name}',
                                  ),
                                  label: '+${cardKeywordLabel(keyword, words)}',
                                  background: colors.emberSoft,
                                  foreground: colors.onEmberSoft,
                                  borderColor: colors.ember,
                                  fontSize: 9.5,
                                ),
                            ],
                            right: [
                              if (showsPower)
                                if (powerModified)
                                  _StatPill.changed(
                                    context,
                                    key: const ValueKey(
                                      'corsair_tile_power_pill',
                                    ),
                                    value: power,
                                    isUp: power > definition.power!,
                                    isGood: power > definition.power!,
                                    fontSize: 16,
                                  )
                                else
                                  _StatPill(
                                    label: '$power',
                                    background: colors.surface,
                                    foreground: colors.ink,
                                    fontSize: 16,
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
                            ],
                          ),
                        ),
                        if (cue != null && cue.isAsked)
                          Align(
                            alignment: const Alignment(0, 0.1),
                            child: _CueSign(
                              cue: cue,
                              size: width * 0.34,
                              place: place,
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
      ),
    );
  }
}

/// What differs from the printed card: on the left its cost and what it was
/// granted, on the right its power and the Energy on it.
class const _Changes({
  required final List<Widget> left,
  required final List<Widget> right,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => FittedBox(
      fit: .scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: box.maxWidth),
        child: Row(
          mainAxisAlignment: .spaceBetween,
          crossAxisAlignment: .start,
          spacing: 2,
          children: [
            Column(crossAxisAlignment: .start, spacing: 2, children: left),
            Column(crossAxisAlignment: .end, spacing: 2, children: right),
          ],
        ),
      ),
    ),
  );
}

/// The round sign on a card that can be chosen, or that is chosen.
class const _CueSign({
  required final CardCue cue,
  required final double size,
  final int? place,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isChosen = cue == .chosen;
    return Container(
      key: const ValueKey('corsair_tile_cue'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: .circle,
        color: isChosen ? colors.brand : colors.ember,
        border: Border.all(color: colors.surface, width: 2),
      ),
      child: place == null
          ? Icon(
              cue.icon,
              size: size * 0.6,
              color: isChosen ? colors.onBrand : colors.ground,
            )
          : FittedBox(
              child: Padding(
                padding: const .symmetric(horizontal: 8),
                child: Text(
                  '$place',
                  style: context.texts.label.copyWith(color: colors.onBrand),
                ),
              ),
            ),
    );
  }
}

/// A card that is only looked at: its picture, or a drawn one of that size.
class const LargeCard({
  required final CardDefinition definition,
  required final GameWords words,
  required final double width,
  final CardArtBuilder? artBuilder,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(width * 0.05),
    child: SizedBox(
      width: width,
      height: BoardCardTile.heightFor(width),
      child: CardArt(
        card: definition,
        builder: artBuilder,
        fallback: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: .linear((width / 110).clamp(1, 2.6))),
          child: DrawnCard(
            definition: definition,
            words: words,
            counter: definition.counter,
            hasTrigger: definition.triggerText.isNotEmpty,
          ),
        ),
      ),
    ),
  );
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

/// A whole card, drawn from what is known about it, for all that have no
/// picture. Its numbers are where a printed card has them.
class const DrawnCard({
  required final CardDefinition definition,
  required final GameWords words,
  required final int counter,
  required final bool hasTrigger,

  /// Whether its cost and its power are on it, or on something above it.
  final bool showsCost = true,
  final bool showsPower = true,
  super.key,
}) extends StatelessWidget {
  /// How far its numbers are from its edges.
  static const inset = 5.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    final CardDefinition(:keywords, :cost, :power, :type) = definition;
    final below = [
      if (type == .event || type == .stage)
        Text(
          words.cardType(type).toUpperCase(),
          style: texts.tiny.copyWith(fontSize: 9, height: 1.1),
        ),
      if (counter > 0)
        _StatPill(
          key: const ValueKey('corsair_tile_counter_pill'),
          label: _formatCounterPill(counter),
          background: colors.emberSoft,
          foreground: colors.onEmberSoft,
        ),
      if (hasTrigger)
        _StatPill(
          key: const ValueKey('corsair_tile_trigger_pill'),
          label: triggerBadgeLabel(words),
          background: colors.brandSoft,
          foreground: colors.onBrandSoft,
        ),
    ];
    return ColoredBox(
      color: colors.raised,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          _ColorStrip(
            colors: definition.colors,
            brightness: RealmStyle.of(context).brightness,
          ),
          Expanded(
            child: Stack(
              fit: .expand,
              children: [
                CardFallbackArt(card: definition),
                Positioned(
                  top: 0,
                  left: inset,
                  right: inset,
                  child: _Changes(
                    left: [
                      if (type == .leader)
                        _StatPill(
                          key: const ValueKey('corsair_tile_life_pill'),
                          label:
                              '${words.life.characters.first}'
                              '${definition.life ?? 0}',
                          background: colors.leafSoft,
                          foreground: colors.onLeafSoft,
                        )
                      else if (cost != null && showsCost)
                        _StatPill(
                          key: const ValueKey('corsair_tile_cost_pill'),
                          label: '$cost',
                          background: colors.sunken,
                          foreground: colors.ink,
                        ),
                    ],
                    right: [
                      if (power != null && type != .stage && showsPower)
                        _StatPill(
                          label: '$power',
                          background: colors.surface,
                          foreground: colors.ink,
                          fontSize: 14,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 3, 4, 3),
            child: Column(
              crossAxisAlignment: .start,
              spacing: 2,
              children: [
                _Name(
                  definition.name,
                  maxLines: keywords.isEmpty || below.isEmpty ? 2 : 1,
                  style: texts.tiny.copyWith(
                    color: colors.ink,
                    fontWeight: .w600,
                    fontSize: 11,
                    height: 1.1,
                  ),
                ),
                if (keywords.isNotEmpty)
                  Text(
                    keywords.map((k) => cardKeywordLabel(k, words)).join(' · '),
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: texts.tiny.copyWith(
                      color: colors.brand,
                      fontWeight: .w600,
                      fontSize: 9.5,
                      height: 1.1,
                    ),
                  ),
                if (below.isNotEmpty)
                  FittedBox(
                    fit: .scaleDown,
                    alignment: .centerLeft,
                    child: Row(spacing: 3, children: below),
                  ),
              ],
            ),
          ),
        ],
      ),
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
    this.fontSize = 11,
    super.key,
  });

  /// A number that is not the printed one.
  factory _StatPill.changed(
    BuildContext context, {
    required int value,
    required bool isUp,
    required bool isGood,
    double fontSize = 11,
    Key? key,
  }) {
    final colors = context.colors;
    final (background, foreground, border) = isGood
        ? (colors.leafSoft, colors.onLeafSoft, colors.leaf)
        : (colors.dangerSoft, colors.onDangerSoft, colors.danger);
    return _StatPill(
      key: key,
      prefix: isUp ? '↑' : '↓',
      label: '$value',
      background: background,
      foreground: foreground,
      borderColor: border,
      fontSize: fontSize,
    );
  }

  final String? prefix;
  final IconData? icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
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
        child: content,
      ),
    );
  }
}
