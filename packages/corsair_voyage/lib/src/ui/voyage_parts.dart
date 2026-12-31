import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'voyage_texts.dart';

/// Builds the picture of a card, which another package draws. A tap on it
/// shows the whole card.
typedef VoyageCardBuilder = Widget Function(CardDefinition card);

/// What something in a voyage is about, which decides its color.
enum VoyageTone {
  /// Gold.
  gold,

  /// Treasures and rare cards.
  treasure,

  /// Cards.
  card,

  /// Lives.
  life,

  /// Better cards.
  upgrade,

  /// None of them.
  calm;

  /// The color itself, a ground in it, and what can be read on that.
  ({Color solid, Color soft, Color onSoft}) of(BuildContext context) {
    final colors = context.colors;
    return switch (this) {
      gold => (
        solid: colors.ember,
        soft: colors.emberSoft,
        onSoft: colors.onEmberSoft,
      ),
      treasure => (
        solid: colors.rare,
        soft: HSLColor.fromColor(colors.rare)
            .withSaturation(0.5)
            .withLightness(
              RealmStyle.of(context).brightness == .dark ? 0.2 : 0.9,
            )
            .toColor(),
        onSoft: colors.ink,
      ),
      card => (
        solid: colors.brand,
        soft: colors.brandSoft,
        onSoft: colors.onBrandSoft,
      ),
      life => (
        solid: colors.danger,
        soft: colors.dangerSoft,
        onSoft: colors.onDangerSoft,
      ),
      upgrade => (
        solid: colors.leaf,
        soft: colors.leafSoft,
        onSoft: colors.onLeafSoft,
      ),
      calm => (solid: colors.inkSoft, soft: colors.sunken, onSoft: colors.ink),
    };
  }
}

/// What happens at a place, in the middle of the page.
class VoyageSheet extends StatelessWidget {
  /// Creates a [VoyageSheet].
  const VoyageSheet({
    required this.title,
    super.key,
    this.icon,
    this.tone = .calm,
    this.children = const [],
  });

  /// Above [title].
  final IconData? icon;

  /// Of the [icon].
  final VoyageTone tone;

  /// A few words.
  final String title;

  /// Below the [title].
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 820),
      child: RealmCard(
        padding: const .symmetric(horizontal: 24, vertical: 18),
        child: DefaultTextStyle.merge(
          textAlign: .center,
          child: Column(
            mainAxisSize: .min,
            spacing: 10,
            children: [
              if (icon case final icon?)
                VoyageBadge(icon: icon, tone: tone, size: 64),
              Semantics(
                header: true,
                child: Text(title, style: context.texts.title),
              ),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

/// An icon on the color of its [tone].
class VoyageBadge extends StatelessWidget {
  /// Creates a [VoyageBadge].
  const VoyageBadge({
    required this.icon,
    required this.tone,
    super.key,
    this.size = 44,
    this.isOn = true,
  });

  /// What is on it.
  final IconData icon;

  /// Its color.
  final VoyageTone tone;

  /// How wide and tall it is.
  final double size;

  /// Whether it has its color.
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isOn ? tone.of(context).solid : colors.sunken,
        borderRadius: context.isInk ? null : Leaf.radius(size * 0.4),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Icon(
          icon,
          size: size * 0.6,
          color: isOn ? colors.surface : colors.inkSoft,
        ),
      ),
    );
  }
}

/// How much gold the player gets, large.
class GoldGain extends StatelessWidget {
  /// Creates a [GoldGain].
  const GoldGain(this.gold, {super.key});

  /// How much.
  final int gold;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.ember;
    return Row(
      mainAxisSize: .min,
      spacing: 10,
      children: [
        Icon(RealmIcons.coins, size: 44, color: color),
        Flexible(
          child: Text(
            '+$gold gold',
            style: context.texts.display.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// A sentence in which each amount of gold has its color and its icon.
class GoldText extends StatelessWidget {
  /// Creates a [GoldText].
  const GoldText(this.text, {super.key});

  /// The sentence.
  final String text;

  static final _amount = RegExp(r'\d+ gold');

  @override
  Widget build(BuildContext context) {
    final amounts = _amount.allMatches(text).toList();
    if (amounts.isEmpty) {
      return Text(text);
    }
    final color = context.colors.ember;
    var end = 0;
    return Text.rich(
      TextSpan(
        children: [
          for (final amount in amounts) ...[
            TextSpan(text: text.substring(end, amount.start)),
            WidgetSpan(
              alignment: .middle,
              child: Padding(
                padding: const .only(right: 4),
                child: Icon(RealmIcons.coins, size: 20, color: color),
              ),
            ),
            TextSpan(
              text: text.substring(amount.start, end = amount.end),
              style: TextStyle(color: color, fontWeight: .w700),
            ),
          ],
          TextSpan(text: text.substring(end)),
        ],
      ),
    );
  }
}

/// [VoyageChoice]s side by side and equally tall where there is room, or below
/// each other.
class VoyageChoices extends StatelessWidget {
  /// Creates [VoyageChoices].
  const VoyageChoices({required this.children, super.key});

  /// From left to right.
  final List<Widget> children;

  static const double _gap = 16;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = (constraints.maxWidth + _gap) / children.length - _gap;
      if (width < 280 * MediaQuery.textScalerOf(context).scale(16) / 16) {
        return Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: children,
        );
      }
      return Center(
        child: SizedBox(
          width: math.min(
            constraints.maxWidth,
            children.length * (460 + _gap) - _gap,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: .stretch,
              spacing: _gap,
              children: [for (final child in children) Expanded(child: child)],
            ),
          ),
        ),
      );
    },
  );
}

/// One thing that the player can choose, in the color of what it brings.
class VoyageChoice extends StatelessWidget {
  /// Creates a [VoyageChoice].
  const VoyageChoice({
    required this.name,
    required this.icon,
    required this.tone,
    required this.label,
    required this.onPressed,
    super.key,
    this.picture,
    this.closed = 'Not possible now.',
    this.children = const [],
  });

  /// Its key and its identifier.
  final String name;

  /// What it brings.
  final IconData icon;

  /// Instead of the [icon], if there is something to see.
  final Widget? picture;

  /// Its color.
  final VoyageTone tone;

  /// What the player does.
  final String label;

  /// `null` turns it off.
  final VoidCallback? onPressed;

  /// Why it is off, if it is.
  final String closed;

  /// Below the [label].
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final (:solid, :soft, :onSoft) = tone.of(context);
    final isOpen = onPressed != null;
    final ink = isOpen ? onSoft : colors.inkSoft;
    return Semantics(
      identifier: name,
      child: RealmPressable.builder(
        key: ValueKey(name),
        onPressed: onPressed,
        builder: (context, states) {
          final isLit =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: style.isInk
                ? style.plate(
                    .card,
                    color: isOpen ? soft : colors.surface,
                    line: isOpen && isLit ? solid : null,
                    width: 2,
                    under: isOpen ? solid : colors.line,
                    reach: isLit ? 9 : 5,
                    dots: isOpen ? solid.withValues(alpha: 0.22) : null,
                  )
                : BoxDecoration(
                    color: isOpen ? soft : colors.surface,
                    borderRadius: Leaf.card,
                    border: Border.all(
                      color: !isOpen
                          ? colors.line
                          : isLit
                          ? solid
                          : Color.lerp(soft, solid, 0.55)!,
                      width: 2,
                    ),
                    boxShadow: [
                      if (isLit && isOpen)
                        BoxShadow(
                          color: solid.withValues(alpha: 0.45),
                          blurRadius: 18,
                        ),
                    ],
                  ),
            child: PressTint(
              states: states,
              part: .card,
              color: solid,
              child: Padding(
                padding: const .all(16),
                child: Row(
                  crossAxisAlignment: .start,
                  spacing: 14,
                  children: [
                    picture ??
                        VoyageBadge(icon: icon, tone: tone, isOn: isOpen),
                    Expanded(
                      child: DefaultTextStyle.merge(
                        style: TextStyle(color: ink),
                        child: Column(
                          crossAxisAlignment: .stretch,
                          spacing: 10,
                          children: [
                            Text(
                              label,
                              style: context.texts.name.copyWith(color: ink),
                            ),
                            ...children,
                            if (!isOpen)
                              Text(closed, style: context.texts.small),
                          ],
                        ),
                      ),
                    ),
                    Icon(
                      isOpen ? RealmIcons.chevronRight : RealmIcons.lock,
                      size: 20,
                      color: ink,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One thing that a choice costs or brings.
class OutcomeChip extends StatelessWidget {
  /// Creates an [OutcomeChip].
  const OutcomeChip(this.part, {super.key});

  /// What to say.
  final OutcomePart part;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = switch (part.kind) {
      .loss => colors.danger,
      .gold => colors.ember,
      .gain => colors.leaf,
      .nothing => colors.ink,
    };
    return DecoratedBox(
      decoration: RealmStyle.of(context).plate(.small, color: colors.surface),
      child: Padding(
        padding: const .symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: .min,
          spacing: 6,
          children: [
            Icon(part.icon, size: 18, color: color),
            Flexible(
              child: Text(
                part.text,
                style: context.texts.small.copyWith(
                  color: color,
                  fontWeight: .w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A part of a page, with a heading.
class VoyageSection extends StatelessWidget {
  /// Creates a [VoyageSection].
  const VoyageSection({
    required this.icon,
    required this.title,
    required this.children,
    super.key,
    this.tone = .card,
  });

  /// In front of [title].
  final IconData icon;

  /// Of the [icon].
  final VoyageTone tone;

  /// A few words.
  final String title;

  /// From the top to the bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const .all(16),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Row(
          spacing: 8,
          children: [
            Icon(icon, size: 22, color: tone.of(context).solid),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: context.texts.name),
              ),
            ),
          ],
        ),
        ...children,
      ],
    ),
  );
}

/// The kinds of button that [VoyageButton] can be.
typedef VoyageButtonKind = RealmButton Function({
  required VoidCallback? onPressed,
  required Widget child,
  Key? key,
  Widget? icon,
});

/// A button whose [name] is its key and its identifier.
class VoyageButton extends StatelessWidget {
  /// Creates a [VoyageButton].
  const VoyageButton({
    required this.name,
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.iconColor,
    this.kind = RealmButton.outline,
  });

  /// For tests.
  final String name;

  /// What it does.
  final String label;

  /// In front of [label].
  final IconData? icon;

  /// If it is not that of the [label]. Not used while the button is off.
  final Color? iconColor;

  /// `null` turns it off.
  final VoidCallback? onPressed;

  /// How it looks.
  final VoyageButtonKind kind;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: kind(
      key: ValueKey(name),
      onPressed: onPressed,
      icon: icon == null
          ? null
          : Icon(icon, color: onPressed == null ? null : iconColor),
      child: Text(label),
    ),
  );
}

/// How wide pages with cards are, so that the cards can be read.
const double cardPageWidth = 1240;

/// Things of the same width side by side, two or more in a row. A few of them
/// get larger. Those of one row are equally tall, so that the buttons of
/// [VoyageCard]s are level, no matter what is said about each card.
class VoyageGrid extends StatelessWidget {
  /// Creates a [VoyageGrid].
  const VoyageGrid({required this.children, super.key});

  /// From left to right.
  final List<Widget> children;

  static const double _gap = 12;

  /// Between these, a card can be read, and fits a screen with its button.
  static const double _narrowest = 220;
  static const double _widest = 300;

  /// How many fit side by side in [width] and can be read.
  static int _fitting(double width) => (width + _gap) ~/ (_narrowest + _gap);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = math.max(
        2,
        math.min(children.length, _fitting(constraints.maxWidth)),
      );
      final width = math.min(
        _widest,
        (constraints.maxWidth - _gap * (columns - 1)) / columns - 0.01,
      );
      // Side by side, their texts would copy as a jumble.
      return SelectionContainer.disabled(
        child: _LevelGrid(
          columns: columns,
          childWidth: width,
          gap: _gap,
          runGap: 16,
          children: children,
        ),
      );
    },
  );
}

/// Lays out its children in rows, and makes those of one row as tall as the
/// tallest. An [IntrinsicHeight] can't, because the pictures of cards have a
/// [LayoutBuilder].
class _LevelGrid extends MultiChildRenderObjectWidget {
  const _LevelGrid({
    required this.columns,
    required this.childWidth,
    required this.gap,
    required this.runGap,
    required super.children,
  });

  final int columns;
  final double childWidth;
  final double gap;
  final double runGap;

  @override
  _RenderLevelGrid createRenderObject(BuildContext context) =>
      _RenderLevelGrid(this);

  @override
  void updateRenderObject(BuildContext context, _RenderLevelGrid object) =>
      object.grid = this;
}

class _LevelGridSlot extends ContainerBoxParentData<RenderBox> {}

class _RenderLevelGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LevelGridSlot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LevelGridSlot> {
  _RenderLevelGrid(this._grid);

  _LevelGrid _grid;

  _LevelGrid get grid => _grid;

  set grid(_LevelGrid grid) {
    final old = _grid;
    _grid = grid;
    if (old.columns != grid.columns ||
        old.childWidth != grid.childWidth ||
        old.gap != grid.gap ||
        old.runGap != grid.runGap) {
      markNeedsLayout();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LevelGridSlot) {
      child.parentData = _LevelGridSlot();
    }
  }

  @override
  void performLayout() {
    final _LevelGrid(:columns, :childWidth, :gap, :runGap) = _grid;
    final children = getChildrenAsList();
    final rowWidth = columns * (childWidth + gap) - gap;
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : rowWidth;
    // A single row is in the middle, and more of them start at the left.
    final used = children.length <= columns
        ? children.length * (childWidth + gap) - gap
        : width;
    final left = math.max<double>(0, (width - used) / 2);
    var top = 0.0;
    for (final row in [
      for (var i = 0; i < children.length; i += columns)
        children.sublist(i, math.min(i + columns, children.length)),
    ]) {
      final free = BoxConstraints.tightFor(width: childWidth);
      var height = 0.0;
      for (final child in row) {
        child.layout(free, parentUsesSize: true);
        height = math.max(height, child.size.height);
      }
      for (final (column, child) in row.indexed) {
        child.layout(free.copyWith(minHeight: height), parentUsesSize: true);
        (child.parentData! as _LevelGridSlot).offset = Offset(
          left + column * (childWidth + gap),
          top,
        );
      }
      top += height + runGap;
    }
    size = constraints.constrain(Size(width, math.max(0, top - runGap)));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// A card with words and a button below it. In a [VoyageGrid], the button is at
/// the bottom of the row.
class VoyageCard extends StatelessWidget {
  /// Creates a [VoyageCard].
  const VoyageCard({
    required this.picture,
    super.key,
    this.captions = const [],
    this.cardText,
    this.words = const GameWords(),
    this.button,
  });

  /// The card.
  final Widget picture;

  /// What there is to say about it, one line each.
  final List<String> captions;

  /// What it does that is not on its picture, below the [captions].
  final String? cardText;

  /// How the game calls things, for the [cardText].
  final GameWords words;

  /// What the player can do with it.
  final Widget? button;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    mainAxisAlignment: .spaceBetween,
    spacing: 6,
    children: [
      Column(
        crossAxisAlignment: .stretch,
        spacing: 6,
        children: [
          picture,
          for (final caption in captions)
            Text(
              caption,
              style: context.texts.small.copyWith(color: context.colors.ink),
              textAlign: .center,
            ),
          if (cardText case final text?)
            EffectText(
              text,
              words: words,
              style: context.texts.small.copyWith(color: context.colors.ink),
              textAlign: .center,
            ),
        ],
      ),
      ?button,
    ],
  );
}

/// A card that the player could get.
@immutable
class VoyageOffer {
  /// Creates a [VoyageOffer].
  const VoyageOffer({
    required this.id,
    required this.card,
    required this.words,
    required this.picture,
    required this.captions,
    required this.button,
  });

  /// The card before any upgrades, whose number an upgraded one does not have.
  final String id;

  /// What it is, with its upgrades.
  final CardDefinition card;

  /// How the game calls things.
  final GameWords words;

  /// How it looks.
  final Widget picture;

  /// What there is to say about it that is not on it, one line each.
  final List<String> captions;

  /// Gets it.
  final Widget button;

  Key get _key => ValueKey('corsair_voyage_offer_$id');
}

/// The cards that the player can choose from: side by side, or on a phone below
/// each other with the words beside them, so that three are in sight at once.
class VoyageOffers extends StatelessWidget {
  /// Creates [VoyageOffers].
  const VoyageOffers({required this.offers, super.key});

  /// From left to right, or from the top to the bottom.
  final List<VoyageOffer> offers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        VoyageGrid._fitting(constraints.maxWidth) >= 3
        ? VoyageGrid(
            children: [
              for (final offer in offers)
                VoyageCard(
                  key: offer._key,
                  picture: offer.picture,
                  captions: offer.captions,
                  cardText: upgradesText(offer.card),
                  words: offer.words,
                  button: offer.button,
                ),
            ],
          )
        : Column(
            crossAxisAlignment: .stretch,
            spacing: 14,
            children: [
              for (final offer in offers) _OfferRow(offer, key: offer._key),
            ],
          ),
  );
}

class _OfferRow extends StatelessWidget {
  const _OfferRow(this.offer, {super.key});

  final VoyageOffer offer;

  /// Three of them fit a phone, between its bars.
  static const double _pictureWidth = 116;

  /// As tall as a card of that width, so that the button ends where it does.
  static const double _height = _pictureWidth * 88 / 63;

  @override
  Widget build(BuildContext context) {
    final VoyageOffer(:card, :words, :picture, :captions, :button) = offer;
    final texts = context.texts;
    final small = texts.small.copyWith(color: context.colors.ink);
    // On its own, so that a long text before it does not cut it off.
    final added = upgradesText(card) ?? '';
    final text = card.effectText;
    final printed = text.substring(0, text.length - added.length).trimRight();
    return Row(
      crossAxisAlignment: .start,
      spacing: 14,
      children: [
        SizedBox(width: _pictureWidth, child: picture),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _height),
            child: Column(
              crossAxisAlignment: .stretch,
              mainAxisAlignment: .spaceBetween,
              spacing: 6,
              children: [
                Column(
                  crossAxisAlignment: .stretch,
                  spacing: 4,
                  children: [
                    Text(card.nameWithId, style: texts.label),
                    // The whole text is on the large card, which a tap opens.
                    if (printed.isNotEmpty)
                      EffectText(
                        printed,
                        words: words,
                        style: small,
                        maxLines: 4,
                      ),
                    if (added.isNotEmpty)
                      EffectText(added, words: words, style: small),
                    if (captions.isNotEmpty)
                      Text(captions.join(' · '), style: texts.small),
                  ],
                ),
                button,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A treasure that the player has, with what it does.
class TreasureTile extends StatelessWidget {
  /// Creates a [TreasureTile].
  const TreasureTile({required this.treasure, super.key});

  /// What to show.
  final Treasure treasure;

  @override
  Widget build(BuildContext context) => Row(
    key: ValueKey('corsair_voyage_treasure_${treasure.id}'),
    crossAxisAlignment: .start,
    spacing: 12,
    children: [
      TreasurePicture(treasure, size: 52),
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          spacing: 2,
          children: [
            Text(treasure.name, style: context.texts.label),
            Text(treasure.text, style: context.texts.small),
          ],
        ),
      ),
    ],
  );
}
