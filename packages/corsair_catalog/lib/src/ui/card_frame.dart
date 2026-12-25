import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:material_ui/material_ui.dart';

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

/// Human-readable display label for a [CardType].
String formatCardTypeLabel(CardType type) => switch (type) {
  .leader => 'Leader',
  .character => 'Character',
  .event => 'Event',
  .stage => 'Stage',
};

/// Human-readable display label for a [CardKeyword].
String formatCardKeywordLabel(CardKeyword keyword) => switch (keyword) {
  .rush => 'Rush',
  .blocker => 'Blocker',
  .doubleAttack => 'Double Attack',
  .banish => 'Banish',
  .evasive => 'Evasive',
  .steadfast => 'Steadfast',
};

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
/// Renders optional artwork via [Image.network] only when
/// `catalog?.imageUriFor(card)` resolves a valid same-origin URI, automatically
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

  /// Whether this card is visually highlighted as selected.
  final bool selected;

  /// Optional tap handler (for inspecting or selecting the card).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final palettes = [for (final c in card.colors) _paletteFor(c)];
    final primaryPalette = palettes.first;
    final gradientColors = palettes.length >= 2
        ? [palettes.first.accent, palettes[1].accent]
        : [primaryPalette.accent, primaryPalette.accent];

    final displayPower = effectivePower ?? card.power;
    final isPowerModified =
        effectivePower != null &&
        card.power != null &&
        effectivePower != card.power;
    final resourceLabel = catalog?.manifest.resourceLabel ?? 'Energy';
    final imageUri = catalog?.imageUriFor(card);

    final borderColor = selected
        ? colorScheme.primary
        : rested
        ? colorScheme.outline
        : colorScheme.outlineVariant;
    final borderWidth = selected ? 2.5 : 1.0;
    final surfaceColor = rested
        ? colorScheme.surfaceContainerHighest
        : selected
        ? colorScheme.primaryContainer.withValues(alpha: 0.28)
        : colorScheme.surfaceContainerLow;

    final padding = compact
        ? const EdgeInsets.fromLTRB(8, 6, 8, 6)
        : const EdgeInsets.fromLTRB(10, 8, 10, 8);

    final emblem = _GeometricEmblem(
      card: card,
      palettes: palettes,
      compact: compact,
    );

    final artworkBand = SizedBox(
      height: compact ? 42 : 62,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: imageUri != null
            ? Image.network(
                imageUri.toString(),
                fit: BoxFit.cover,
                errorBuilder: (context, _, _) => emblem,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : emblem,
              )
            : emblem,
      ),
    );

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
        Padding(
          padding: padding,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            spacing: compact ? 4 : 6,
            children: [
              _StatBadgeRow(
                card: card,
                primaryPalette: primaryPalette,
                displayPower: displayPower,
                isPowerModified: isPowerModified,
                attachedEnergy: attachedEnergy,
                resourceLabel: resourceLabel,
                rested: rested,
                compact: compact,
              ),
              artworkBand,
              Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      card.name,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (compact
                                  ? textTheme.labelLarge
                                  : textTheme.titleSmall)
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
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
                      '${card.id} • ${formatCardTypeLabel(card.type)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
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
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: compact ? 11 : null,
                  ),
                ),
              if (card.keywords.isNotEmpty)
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final keyword in card.keywords)
                      _KeywordBadge(keyword: keyword, compact: compact),
                  ],
                ),
              if (!compact && card.effectText.isNotEmpty)
                Text(
                  card.effectText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
              if (!compact && card.triggerText.isNotEmpty)
                Text(
                  'Trigger: ${card.triggerText}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final interactive = onTap != null
        ? Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(11),
              child: content,
            ),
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

class _StatBadgeRow extends StatelessWidget {
  const _StatBadgeRow({
    required this.card,
    required this.primaryPalette,
    required this.displayPower,
    required this.isPowerModified,
    required this.attachedEnergy,
    required this.resourceLabel,
    required this.rested,
    required this.compact,
  });

  final CardDefinition card;
  final _CardColorPalette primaryPalette;
  final int? displayPower;
  final bool isPowerModified;
  final int attachedEnergy;
  final String resourceLabel;
  final bool rested;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: .center,
      children: [
        if (card.type == .leader && card.life != null)
          _SolidBadge(
            text: 'Life ${card.life}',
            background: primaryPalette.accent,
            foreground: primaryPalette.onAccent,
            compact: compact,
          )
        else if (card.cost case final cost?)
          _SolidBadge(
            text: 'Cost $cost',
            background: primaryPalette.accent,
            foreground: primaryPalette.onAccent,
            compact: compact,
          ),
        if (displayPower case final power?)
          _SolidBadge(
            text: '$power',
            background: isPowerModified
                ? colorScheme.primary
                : colorScheme.secondaryContainer,
            foreground: isPowerModified
                ? colorScheme.onPrimary
                : colorScheme.onSecondaryContainer,
            compact: compact,
          ),
        if (card.counter > 0)
          _SolidBadge(
            text: '+${card.counter}',
            background: colorScheme.tertiaryContainer,
            foreground: colorScheme.onTertiaryContainer,
            compact: compact,
          ),
        if (attachedEnergy > 0)
          _SolidBadge(
            text: '+$attachedEnergy $resourceLabel',
            background: colorScheme.primaryContainer,
            foreground: colorScheme.onPrimaryContainer,
            compact: compact,
          ),
        if (rested)
          _SolidBadge(
            text: 'Rested',
            background: colorScheme.inverseSurface,
            foreground: colorScheme.onInverseSurface,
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
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 6,
        vertical: compact ? 2 : 3,
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _KeywordBadge extends StatelessWidget {
  const _KeywordBadge({required this.keyword, required this.compact});

  final CardKeyword keyword;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 6,
          vertical: compact ? 1 : 2,
        ),
        child: Text(
          formatCardKeywordLabel(keyword),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurface,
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
    final border = Theme.of(context).colorScheme.surface;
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
    final colorScheme = Theme.of(context).colorScheme;
    final primary = palettes.first.accent;
    final secondary = palettes.length > 1 ? palettes[1].accent : primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: CustomPaint(
        painter: _EmblemPainter(
          type: card.type,
          primary: primary,
          secondary: secondary,
          seed: card.id.hashCode,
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
    final radius = math.min(size.width, size.height) * 0.36;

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
          primary.withValues(alpha: 0.34),
          secondary.withValues(alpha: 0.22),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.4));

    final strokePaint = Paint()
      ..color = primary.withValues(alpha: 0.8)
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
      center.dx + math.cos(accentAngle) * radius * 1.35,
      center.dy + math.sin(accentAngle) * radius * 0.55,
    );
    canvas.drawCircle(orbit, 3, Paint()..color = secondary);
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
    this.onClose,
  });

  /// Card definition to inspect.
  final CardDefinition card;

  /// Optional catalog for resolving image URIs, resource labels, and legality.
  final CardCatalog? catalog;

  /// Optional close callback (defaults to [Navigator.maybePop]).
  final VoidCallback? onClose;

  /// Opens [CardDetailSheet] in a responsive modal dialog.
  static Future<void> show(
    BuildContext context, {
    required CardDefinition card,
    CardCatalog? catalog,
  }) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 720),
        child: CardDetailSheet(
          card: card,
          catalog: catalog,
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final palettes = [for (final c in card.colors) _paletteFor(c)];
    final gradientColors = palettes.length >= 2
        ? [palettes.first.accent, palettes[1].accent]
        : [palettes.first.accent, palettes.first.accent];
    final maxCopies = catalog?.maxCopiesFor(card.baseCardId);
    final imageUri = catalog?.imageUriFor(card);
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
              child: Row(
                crossAxisAlignment: .start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      spacing: 2,
                      children: [
                        Text(card.name, style: textTheme.headlineSmall),
                        Text(
                          '${card.id} • ${formatCardTypeLabel(card.type)} • '
                          '${card.colors.map(formatCardColorLabel).join(' / ')}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Semantics(
                    identifier: 'corsair_card_detail_close',
                    child: IconButton(
                      key: const ValueKey('corsair_card_detail_close'),
                      tooltip: 'Close card details',
                      onPressed: handleClose,
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 14,
                  children: [
                    SizedBox(
                      height: 112,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: imageUri != null
                            ? Image.network(
                                imageUri.toString(),
                                fit: BoxFit.cover,
                                errorBuilder: (context, _, _) => emblem,
                                loadingBuilder: (context, child, progress) =>
                                    progress == null ? child : emblem,
                              )
                            : emblem,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (card.type == .leader && card.life != null)
                          _DetailStatTile(label: 'Life', value: '${card.life}')
                        else if (card.cost case final cost?)
                          _DetailStatTile(label: 'Cost', value: '$cost'),
                        if (card.power case final power?)
                          _DetailStatTile(label: 'Power', value: '$power'),
                        if (card.counter > 0)
                          _DetailStatTile(
                            label: 'Counter',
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
                    if (card.isUnscripted)
                      DecoratedBox(
                        key: const ValueKey('corsair_card_unscripted_banner'),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            spacing: 10,
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: colorScheme.onErrorContainer,
                              ),
                              Expanded(
                                child: Text(
                                  'Unscripted effect — resolve rules text '
                                  'manually during tabletop play.',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onErrorContainer,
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
                              _KeywordBadge(keyword: keyword, compact: false),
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
                          style: textTheme.bodyMedium,
                        ),
                      ),
                    if (card.traits.isNotEmpty)
                      _DetailSection(
                        title: 'Traits',
                        child: Text(
                          card.traits.join(' • '),
                          style: textTheme.bodyMedium,
                        ),
                      ),
                    if (card.effectText.isNotEmpty)
                      _DetailSection(
                        title: 'Effect',
                        child: Text(
                          card.effectText,
                          style: textTheme.bodyMedium,
                        ),
                      ),
                    if (card.triggerText.isNotEmpty)
                      _DetailSection(
                        title: 'Trigger',
                        child: Text(
                          card.triggerText,
                          style: textTheme.bodyMedium,
                        ),
                      ),
                  ],
                ),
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
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(
              label,
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            Text(
              value,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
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
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return Column(
      crossAxisAlignment: .start,
      spacing: 4,
      children: [
        Text(
          title,
          style: textTheme.labelMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        child,
      ],
    );
  }
}
