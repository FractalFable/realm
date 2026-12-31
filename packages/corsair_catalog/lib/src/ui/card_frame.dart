import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'own_card_pictures.dart';

/// Visual palette pair for a [CardColor] with WCAG-compliant foreground contrast.
@immutable
final class _CardColorPalette {
  const _CardColorPalette({
    required this.accent,
    required this.onAccent,
    required this.label,
  });

  final Color accent;
  final Color onAccent;
  final String label;
}

/// Returns a high-contrast accent palette for [color].
_CardColorPalette _paletteFor(CardColor color) => switch (color) {
  .red => const _CardColorPalette(
    accent: Color(0xFFC62828),
    onAccent: Color(0xFFFFFFFF),
    label: 'Red',
  ),
  .green => const _CardColorPalette(
    accent: Color(0xFF2E7D32),
    onAccent: Color(0xFFFFFFFF),
    label: 'Green',
  ),
  .blue => const _CardColorPalette(
    accent: Color(0xFF1565C0),
    onAccent: Color(0xFFFFFFFF),
    label: 'Blue',
  ),
  .purple => const _CardColorPalette(
    accent: Color(0xFF6A1B9A),
    onAccent: Color(0xFFFFFFFF),
    label: 'Purple',
  ),
  .black => const _CardColorPalette(
    accent: Color(0xFF263238),
    onAccent: Color(0xFFFFFFFF),
    label: 'Black',
  ),
  .yellow => const _CardColorPalette(
    accent: Color(0xFFF9A825),
    onAccent: Color(0xFF1A1400),
    label: 'Yellow',
  ),
};

/// Human-readable display label for a [CardColor].
String formatCardColorLabel(CardColor color) => _paletteFor(color).label;

/// The color that stands for [color] on a card.
Color cardColorAccent(CardColor color) => _paletteFor(color).accent;

/// The color of what is written on [cardColorAccent].
Color cardColorOnAccent(CardColor color) => _paletteFor(color).onAccent;

/// Human-readable display label for a [CardAttribute].
String formatCardAttributeLabel(CardAttribute attribute) => switch (attribute) {
  .strike => 'Strike',
  .slash => 'Slash',
  .ranged => 'Ranged',
  .special => 'Special',
  .wisdom => 'Wisdom',
};

/// High-legibility, zero-IP geometric and typographic card widget for a
/// [CardDefinition].
///
/// Renders optional artwork via [CorsairCardArt] only when the player has an own
/// picture or `catalog?.imageUriFor(card)` resolves a valid same-origin URI, automatically
/// falling back to a bespoke geometric emblem frame on load errors or when no
/// image base URL is configured.
class CorsairCardFrame extends StatelessWidget {
  /// Creates a [CorsairCardFrame].
  const CorsairCardFrame({
    required this.card,
    super.key,
    this.catalog,
    this.attachedEnergy = 0,
    this.effectivePower,
    this.rested = false,
    this.compact = false,
    this.showsAllText = false,
    this.fillsHeight = false,
    this.selected = false,
    this.onTap,
  });

  /// Card definition to render.
  final CardDefinition card;

  /// Optional owning catalog used to resolve artwork URIs and resource labels.
  final CardCatalog? catalog;

  /// Number of resource tokens currently attached to this card.
  final int attachedEnergy;

  /// Optional live combat power override (falls back to [CardDefinition.power]).
  final int? effectivePower;

  /// Whether this card is currently in a rested orientation/state.
  final bool rested;

  /// Whether to render a condensed layout for tight spaces (e.g. playmat slots).
  final bool compact;

  /// Whether its texts have all the lines that they need.
  final bool showsAllText;

  /// Whether the picture and the effect share all of the height that there is,
  /// as on a printed card. The height must be bounded then.
  final bool fillsHeight;

  /// Whether this card is visually highlighted as selected.
  final bool selected;

  /// Optional tap handler (for inspecting or selecting the card).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final palettes = [for (final c in card.colors) _paletteFor(c)];
    final primaryPalette = palettes.first;
    final gradientColors = palettes.length >= 2
        ? [palettes.first.accent, palettes[1].accent]
        : [primaryPalette.accent, primaryPalette.accent];

    final displayPower = effectivePower ?? card.power;
    final before = card.changes?.before ?? card;
    final isPowerModified = displayPower != before.power;
    final words = catalog?.words ?? const GameWords();

    final borderColor = selected
        ? colors.brand
        : card.changes != null
        ? colors.rare
        : rested
        ? colors.lineStrong
        : colors.line;
    final borderWidth = selected
        ? 2.5
        : card.changes != null
        ? 4.0
        : 1.0;
    final surfaceColor = rested
        ? colors.sunken
        : selected
        ? colors.brandSoft.withValues(alpha: 0.28)
        : colors.surface;

    final padding = compact
        ? const EdgeInsets.fromLTRB(8, 6, 8, 6)
        : const EdgeInsets.fromLTRB(10, 8, 10, 8);

    final emblem = _GeometricEmblem(
      card: card,
      palettes: palettes,
      compact: compact,
    );

    final artwork = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: CorsairCardArt(
        card: card,
        catalog: catalog,
        fallback: emblem,
        alignment: .center,
      ),
    );
    final effectStyle = (compact ? texts.tiny : texts.small).copyWith(
      color: colors.ink,
    );
    Widget padded(Widget child) => fillsHeight
        ? Expanded(
            child: Padding(padding: padding, child: child),
          )
        : Padding(padding: padding, child: child);

    final content = Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        SizedBox(
          height: compact ? 6 : 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradientColors),
            ),
          ),
        ),
        padded(
          Column(
            mainAxisSize: fillsHeight ? .max : .min,
            crossAxisAlignment: .stretch,
            spacing: compact ? 4 : 6,
            children: [
              _StatBadgeRow(
                card: card,
                primaryPalette: primaryPalette,
                displayPower: displayPower,
                isPowerModified: isPowerModified,
                attachedEnergy: attachedEnergy,
                words: words,
                rested: rested,
                compact: compact,
              ),
              if (fillsHeight)
                Expanded(flex: 3, child: artwork)
              else
                SizedBox(height: compact ? 80 : 84, child: artwork),
              Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      card.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: texts.label.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: .spaceBetween,
                spacing: 6,
                children: [
                  Flexible(
                    child: Text(
                      '${card.printedId} • ${words.cardType(card.type)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: texts.tiny.copyWith(color: colors.inkSoft),
                    ),
                  ),
                  if (card.colors.length > 1) _ColorDots(palettes: palettes),
                ],
              ),
              if (card.traits.isNotEmpty)
                Text(
                  card.traits.join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: texts.small.copyWith(
                    color: colors.inkSoft,
                    fontSize: compact ? 11 : null,
                  ),
                ),
              if (card.keywords.isNotEmpty)
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final keyword in card.keywords)
                      _KeywordBadge(
                        words: words,
                        keyword: keyword,
                        isNew: !before.keywords.contains(keyword),
                        compact: compact,
                      ),
                  ],
                ),
              if (fillsHeight && card.effectText.isNotEmpty)
                Expanded(
                  flex: 2,
                  child: _TextThatFits(
                    card.effectText,
                    words: words,
                    style: effectStyle,
                  ),
                )
              else if (card.effectText.isNotEmpty &&
                  (!compact || card.keywords.isEmpty))
                EffectText(
                  card.effectText,
                  words: words,
                  maxLines: showsAllText
                      ? null
                      : compact || card.keywords.isNotEmpty
                      ? 2
                      : 3,
                  style: effectStyle,
                ),
              if (!compact && card.triggerText.isNotEmpty)
                EffectText(
                  triggerLine(card, words),
                  words: words,
                  maxLines: showsAllText ? null : 1,
                  style: texts.tiny.copyWith(
                    color: colors.inkSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final interactive = onTap != null
        ? RealmPressable(
            onPressed: onTap,
            corners: BorderRadius.circular(11),
            child: content,
          )
        : content;

    final cardBox = DecoratedBox(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: interactive,
      ),
    );

    return Semantics(
      identifier: 'corsair_card_${card.id}',
      button: onTap != null,
      selected: selected,
      child: MergeSemantics(child: cardBox),
    );
  }
}

/// As many whole lines of [text] as there is room for, maybe none.
class const _TextThatFits(
  final String text, {
  required final GameWords words,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: ' ', style: style),
        textDirection: .ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final lines = constraints.maxHeight ~/ painter.height;
      painter.dispose();
      return lines == 0
          ? const SizedBox.shrink()
          : EffectText(text, words: words, maxLines: lines, style: style);
    },
  );
}

class _StatBadgeRow extends StatelessWidget {
  const _StatBadgeRow({
    required this.card,
    required this.primaryPalette,
    required this.displayPower,
    required this.isPowerModified,
    required this.attachedEnergy,
    required this.words,
    required this.rested,
    required this.compact,
  });

  final CardDefinition card;
  final _CardColorPalette primaryPalette;
  final int? displayPower;
  final bool isPowerModified;
  final int attachedEnergy;
  final GameWords words;
  final bool rested;
  final bool compact;

  /// [text] with an arrow if [now] is not the number [before] the upgrades.
  static String _changed(String text, int now, int? before) =>
      before == null || now == before
      ? text
      : '$text ${now > before ? '↑' : '↓'}';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final before = card.changes?.before ?? card;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: .center,
      children: [
        if (card.type == .leader && card.life != null)
          _SolidBadge(
            text: '${words.life} ${card.life}',
            background: card.life == before.life
                ? primaryPalette.accent
                : colors.brand,
            foreground: card.life == before.life
                ? primaryPalette.onAccent
                : colors.onBrand,
            compact: compact,
          )
        else if (card.cost case final cost?)
          _SolidBadge(
            text: _changed('Cost $cost', cost, before.cost),
            background: cost == before.cost
                ? primaryPalette.accent
                : colors.brand,
            foreground: cost == before.cost
                ? primaryPalette.onAccent
                : colors.onBrand,
            compact: compact,
          ),
        if (displayPower case final power?)
          _SolidBadge(
            text: _changed('$power', card.power ?? power, before.power),
            background: isPowerModified ? colors.brand : colors.leafSoft,
            foreground: isPowerModified ? colors.onBrand : colors.onLeafSoft,
            compact: compact,
          ),
        if (card.counter > 0)
          _SolidBadge(
            text: '+${card.counter}',
            background: card.counter == before.counter
                ? colors.emberSoft
                : colors.brand,
            foreground: card.counter == before.counter
                ? colors.onEmberSoft
                : colors.onBrand,
            compact: compact,
          ),
        if (attachedEnergy > 0)
          _SolidBadge(
            text: '+$attachedEnergy ${words.energy}',
            background: colors.brandSoft,
            foreground: colors.onBrandSoft,
            compact: compact,
          ),
        if (rested)
          _SolidBadge(
            text: 'Rested',
            background: colors.night,
            foreground: colors.onNight,
            compact: compact,
          ),
      ],
    );
  }
}

class _SolidBadge extends StatelessWidget {
  const _SolidBadge({
    required this.text,
    required this.background,
    required this.foreground,
    required this.compact,
  });

  final String text;
  final Color background;
  final Color foreground;
  final bool compact;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: RealmStyle.of(context).plate(.small, color: background),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 6,
        vertical: compact ? 2 : 3,
      ),
      child: Text(
        text,
        style: context.texts.tiny.copyWith(
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _KeywordBadge extends StatelessWidget {
  const _KeywordBadge({
    required this.words,
    required this.keyword,
    required this.isNew,
    required this.compact,
  });

  final GameWords words;
  final CardKeyword keyword;

  /// Whether an upgrade brought it.
  final bool isNew;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: RealmStyle.of(context).plate(
        .small,
        color: isNew ? colors.brandSoft : colors.sunken,
        line: colors.line,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 6,
          vertical: compact ? 1 : 2,
        ),
        child: Text(
          words.keyword(keyword),
          style: context.texts.tiny.copyWith(
            color: isNew ? colors.onBrandSoft : colors.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ColorDots extends StatelessWidget {
  const _ColorDots({required this.palettes});

  final List<_CardColorPalette> palettes;

  @override
  Widget build(BuildContext context) {
    final border = context.colors.ground;
    return Row(
      mainAxisSize: .min,
      spacing: 3,
      children: [
        for (final palette in palettes)
          SizedBox(
            width: 10,
            height: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.accent,
                shape: BoxShape.circle,
                border: Border.all(color: border),
              ),
            ),
          ),
      ],
    );
  }
}

class _GeometricEmblem extends StatelessWidget {
  const _GeometricEmblem({
    required this.card,
    required this.palettes,
    required this.compact,
  });

  final CardDefinition card;
  final List<_CardColorPalette> palettes;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :brightness) = RealmStyle.of(context);
    // The accents are made for white text, so they are too dark at night.
    Color ink(_CardColorPalette palette) => brightness == .dark
        ? Color.lerp(palette.accent, const Color(0xFFFFFFFF), 0.4)!
        : palette.accent;
    final primary = ink(palettes.first);
    final secondary = ink(palettes.length > 1 ? palettes[1] : palettes.first);
    Color wash(Color color, double strength) =>
        Color.alphaBlend(color.withValues(alpha: strength), colors.surface);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: .topLeft,
          end: .bottomRight,
          colors: [wash(primary, 0.12), wash(secondary, 0.38)],
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: CustomPaint(
        painter: _EmblemPainter(
          type: card.type,
          primary: primary,
          secondary: secondary,
          seed: card.printedId.hashCode,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _EmblemPainter extends CustomPainter {
  const _EmblemPainter({
    required this.type,
    required this.primary,
    required this.secondary,
    required this.seed,
  });

  final CardType type;
  final Color primary;
  final Color secondary;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.32;

    final gridPaint = Paint()
      ..color = primary.withValues(alpha: 0.14)
      ..strokeWidth = 1;

    final step = math.max<double>(14, size.height / 3);
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height * 0.5, size.height),
        gridPaint,
      );
    }

    final fillPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          primary.withValues(alpha: 0.55),
          secondary.withValues(alpha: 0.35),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.4));

    final strokePaint = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    switch (type) {
      case .leader:
        final star = _starPath(center, radius * 1.15, radius * 0.52, 8);
        canvas
          ..drawPath(star, fillPaint)
          ..drawPath(star, strokePaint);
      case .character:
        final diamond = Path()
          ..moveTo(center.dx, center.dy - radius)
          ..lineTo(center.dx + radius * 0.85, center.dy)
          ..lineTo(center.dx, center.dy + radius)
          ..lineTo(center.dx - radius * 0.85, center.dy)
          ..close();
        canvas
          ..drawPath(diamond, fillPaint)
          ..drawPath(diamond, strokePaint);
      case .event:
        final chevron = Path()
          ..moveTo(center.dx - radius * 1.1, center.dy + radius * 0.5)
          ..lineTo(center.dx - radius * 0.15, center.dy - radius * 0.75)
          ..lineTo(center.dx + radius * 0.15, center.dy + radius * 0.1)
          ..lineTo(center.dx + radius * 1.1, center.dy - radius * 0.65);
        canvas
          ..drawCircle(center, radius * 0.9, fillPaint)
          ..drawPath(chevron, strokePaint);
      case .stage:
        final rect = Rect.fromCenter(
          center: center,
          width: radius * 2.1,
          height: radius * 1.35,
        );
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));
        canvas
          ..drawRRect(rrect, fillPaint)
          ..drawRRect(rrect, strokePaint);
    }

    final accentAngle = (seed % 360) * math.pi / 180;
    final orbit = Offset(
      center.dx + math.cos(accentAngle) * radius * 1.4,
      center.dy + math.sin(accentAngle) * radius * 1.4,
    );
    canvas
      ..drawCircle(center, radius * 1.4, strokePaint..strokeWidth = 0.8)
      ..drawCircle(orbit, 3.5, Paint()..color = secondary);
  }

  Path _starPath(Offset center, double outer, double inner, int points) {
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outer : inner;
      final angle = -math.pi / 2 + i * math.pi / points;
      final point = Offset(
        center.dx + math.cos(angle) * r,
        center.dy + math.sin(angle) * r,
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_EmblemPainter oldDelegate) =>
      oldDelegate.type != type ||
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary ||
      oldDelegate.seed != seed;
}

/// Detailed inspector dialog/sheet displaying all metadata, stats, keywords,
/// traits, rules text, trigger text, and scripting status for a
/// [CardDefinition].
class CardDetailSheet extends StatelessWidget {
  /// Creates a [CardDetailSheet].
  const CardDetailSheet({
    required this.card,
    super.key,
    this.catalog,
    this.actions,
    this.onClose,
  });

  /// Card definition to inspect.
  final CardDefinition card;

  /// Optional catalog for resolving image URIs, resource labels, and legality.
  final CardCatalog? catalog;

  /// What the player can do with the card, below its picture.
  final Widget? actions;

  /// Optional close callback (defaults to [Navigator.maybePop]).
  final VoidCallback? onClose;

  static bool _hasPicture(
    BuildContext context,
    CardDefinition card,
    CardCatalog? catalog,
  ) =>
      OwnCardPictures.maybeOf(context)?.pictureOf(card) != null ||
      catalog?.imageUriFor(card) != null;

  /// Opens [CardDetailSheet] in a responsive modal dialog.
  static Future<void> show(
    BuildContext context, {
    required CardDefinition card,
    CardCatalog? catalog,
    Widget? actions,
  }) => showRealmDialog<void>(
    context: context,
    builder: (dialogContext) => SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            // Room for the picture beside the text.
            maxWidth: _hasPicture(dialogContext, card, catalog) ? 960 : 520,
            maxHeight: 820,
          ),
          child: Semantics(
            role: SemanticsRole.dialog,
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: card.nameWithId,
            child: RealmCard(
              margin: const EdgeInsets.all(16),
              child: CardDetailSheet(
                card: card,
                catalog: catalog,
                actions: actions,
                onClose: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final palettes = [for (final c in card.colors) _paletteFor(c)];
    final gradientColors = palettes.length >= 2
        ? [palettes.first.accent, palettes[1].accent]
        : [palettes.first.accent, palettes.first.accent];
    final words = catalog?.words ?? const GameWords();
    final maxCopies = catalog?.maxCopiesFor(card.baseCardId);
    final emblem = _GeometricEmblem(
      card: card,
      palettes: palettes,
      compact: false,
    );

    void handleClose() {
      if (onClose case final close?) {
        close();
      } else {
        Navigator.of(context).maybePop();
      }
    }

    final hasPicture = _hasPicture(context, card, catalog);
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: CorsairCardArt(
        card: card,
        catalog: catalog,
        fallback: emblem,
        alignment: .center,
        // A player's own picture can have any shape.
        fit: .contain,
      ),
    );

    Widget details({required Widget? pictureAbove}) => Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            crossAxisAlignment: .start,
            children: [
              Expanded(
                child: RealmSelectionArea(
                  child: Column(
                    crossAxisAlignment: .start,
                    spacing: 2,
                    children: [
                      Text(card.name, style: texts.heading),
                      Text(
                        '${card.printedId} • ${words.cardType(card.type)} • '
                        '${card.colors.map(formatCardColorLabel).join(' / ')}',
                        style: texts.small.copyWith(color: colors.inkSoft),
                      ),
                    ],
                  ),
                ),
              ),
              Semantics(
                identifier: 'corsair_card_detail_close',
                child: RealmIconButton(
                  key: const ValueKey('corsair_card_detail_close'),
                  tooltip: 'Close card details',
                  onPressed: handleClose,
                  icon: const Icon(RealmIcons.close),
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: RealmSelectionArea(
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 14,
                children: [
                  ?pictureAbove,
                  // Side by side, they would copy as a jumble.
                  SelectionContainer.disabled(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (card.type == .leader && card.life != null)
                          _DetailStatTile(
                            label: words.life,
                            value: '${card.life}',
                          )
                        else if (card.cost case final cost?)
                          _DetailStatTile(label: 'Cost', value: '$cost'),
                        if (card.power case final power?)
                          _DetailStatTile(label: 'Power', value: '$power'),
                        if (card.counter > 0)
                          _DetailStatTile(
                            label: words.counter,
                            value: '+${card.counter}',
                          ),
                        if (card.setCode.isNotEmpty)
                          _DetailStatTile(label: 'Set', value: card.setCode),
                        if (maxCopies != null)
                          _DetailStatTile(
                            label: 'Deck Limit',
                            value: maxCopies == 0 ? 'Banned' : 'Max $maxCopies',
                          ),
                      ],
                    ),
                  ),
                  ?actions,
                  ?OwnCardPictures.maybeOf(context)?.actionsFor(card),
                  if (card.isUnscripted)
                    DecoratedBox(
                      key: const ValueKey('corsair_card_unscripted_banner'),
                      decoration: RealmStyle.of(context)
                          .plate(.small, color: colors.dangerSoft),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          spacing: 10,
                          children: [
                            Icon(RealmIcons.info, color: colors.onDangerSoft),
                            Expanded(
                              child: Text(
                                'Unscripted effect — resolve rules text '
                                'manually during tabletop play.',
                                style: texts.small.copyWith(
                                  color: colors.onDangerSoft,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (card.keywords.isNotEmpty)
                    _DetailSection(
                      title: 'Keywords',
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final keyword in card.keywords)
                            _KeywordBadge(
                              words: words,
                              keyword: keyword,
                              isNew: !(card.changes?.before ?? card).keywords
                                  .contains(keyword),
                              compact: false,
                            ),
                        ],
                      ),
                    ),
                  if (card.attributes.isNotEmpty)
                    _DetailSection(
                      title: 'Attributes',
                      child: Text(
                        card.attributes
                            .map(formatCardAttributeLabel)
                            .join(', '),
                        style: texts.body,
                      ),
                    ),
                  if (card.traits.isNotEmpty)
                    _DetailSection(
                      title: 'Traits',
                      child: Text(card.traits.join(' • '), style: texts.body),
                    ),
                  if (card.ownText.isNotEmpty)
                    _DetailSection(
                      title: 'Effect',
                      child: EffectText(
                        card.ownText,
                        words: words,
                        style: texts.body,
                      ),
                    ),
                  if (card.triggerText.isNotEmpty)
                    TriggerText(
                      card.triggerText,
                      words: words,
                      style: texts.body,
                    ),
                  for (final (:name, :text) in card.upgradeNotes)
                    _DetailSection(
                      title: 'Upgrade: $name',
                      child: EffectText(text, words: words, style: texts.body),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    return Semantics(
      identifier: 'corsair_card_detail_sheet',
      scopesRoute: true,
      explicitChildNodes: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            SizedBox(
              height: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: gradientColors),
                ),
              ),
            ),
            Flexible(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (!hasPicture) {
                    return details(
                      pictureAbove: SizedBox(height: 144, child: picture),
                    );
                  }
                  final whole = AspectRatio(
                    aspectRatio: cardAspectRatio,
                    child: picture,
                  );
                  if (constraints.maxWidth <
                      560 * MediaQuery.textScalerOf(context).scale(1)) {
                    return details(
                      pictureAbove: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: whole,
                        ),
                      ),
                    );
                  }
                  return Row(
                    crossAxisAlignment: .start,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.min(440, constraints.maxWidth / 2),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 0, 20),
                          child: whole,
                        ),
                      ),
                      Expanded(child: details(pictureAbove: null)),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailStatTile extends StatelessWidget {
  const _DetailStatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return DecoratedBox(
      decoration: RealmStyle.of(context).plate(.small, color: colors.sunken),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(label, style: texts.tiny.copyWith(color: colors.inkSoft)),
            Text(
              value,
              style: texts.name.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Column(
      crossAxisAlignment: .start,
      spacing: 4,
      children: [
        Text(
          title,
          style: texts.small.copyWith(
            color: colors.inkSoft,
            fontWeight: FontWeight.w700,
          ),
        ),
        child,
      ],
    );
  }
}
