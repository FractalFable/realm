import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_preview.dart';
import 'card_tile.dart';
import 'table_zones.dart';

/// The Life of a player, stacked as on a real table: the top card is closest
/// to the opponent and lies over the others, and the bottom one is closest to
/// its owner. How many there are is written beside the cards, never on them.
class const LifeArea({
  /// Whether it belongs to the side at the bottom of the table.
  required final bool isMine,

  /// The cards, from the top one to the bottom one.
  required final List<ProjectedLifeSlot> life,
  required final CardCatalog catalog,
  required final double width,
  required final double height,

  /// Opens a card that lies face up.
  required final ValueChanged<CardDefinition> onInspect,
  super.key,
}) extends StatefulWidget {
  @override
  State<LifeArea> createState() => _LifeAreaState();
}

class _LifeAreaState extends State<LifeArea> {
  Timer? _flashTimer;
  int _flashDelta = 0; // <0 damage, >0 gain, 0 idle.

  @override
  void didUpdateWidget(LifeArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    final delta = widget.life.length - oldWidget.life.length;
    if (delta != 0 && !MediaQuery.disableAnimationsOf(context)) {
      _flashTimer?.cancel();
      setState(() => _flashDelta = delta);
      _flashTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted) setState(() => _flashDelta = 0);
      });
    }
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  CardDefinition? _faceOf(ProjectedLifeSlot slot) =>
      slot.faceUp ? widget.catalog[slot.cardId ?? ''] : null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final LifeArea(:isMine, :life, :catalog, :onInspect) = widget;
    final words = catalog.words;
    final layout = _LifeLayout(
      Size(widget.width, widget.height),
      count: life.length,
      isMine: isMine,
    );
    final faces = [for (final slot in life) _faceOf(slot)];
    final open = faces.nonNulls.toList();
    final (ground, line) = switch (_flashDelta) {
      < 0 => (colors.dangerSoft, colors.danger),
      > 0 => (colors.emberSoft, colors.ember),
      _ => (colors.surface, colors.line),
    };

    final count = _LifeCount(
      label: words.life,
      count: life.length,
      isBeside: layout.isBeside,
      scale: layout.scale,
    );
    final cards = Stack(
      children: [
        Positioned.fromRect(rect: layout.label, child: count),
        // The bottom card first, so that the top one lies over all others.
        for (var i = life.length - 1; i >= 0; i--)
          Positioned.fromRect(
            key: ValueKey('life_${life.length - i}'),
            rect: layout.cardAt(i),
            child: switch (faces[i]) {
              final card? => PreviewOnHover(
                card: PreviewedCard(definition: card, words: words),
                child: CardFace(
                  card: card,
                  isMine: isMine,
                  words: words,
                  isMarked: true,
                ),
              ),
              null => CardFace(isMine: isMine, words: words),
            },
          ),
      ],
    );

    // The size changes at once, as that of the cards does.
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: [
          '${words.life}: ${life.length}',
          if (open.isNotEmpty)
            'face up: ${open.map((card) => card.nameWithId).join(', ')}',
        ].join(', '),
        button: open.isNotEmpty,
        onTap: open.isEmpty ? null : () => onInspect(open.first),
        child: GestureDetector(
          excludeFromSemantics: true,
          // What can be seen of a card can be too thin for a finger, so the
          // closest one that lies face up is meant.
          onTapUp: open.isEmpty
              ? null
              : (tap) => onInspect(
                  faces[layout.closestTo(tap.localPosition.dy, [
                    for (final (i, face) in faces.indexed)
                      if (face != null) i,
                  ])]!,
                ),
          child: AnimatedContainer(
            key: const ValueKey('corsair_life_column'),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: ground,
              borderRadius: BorderRadius.circular(10),
            ),
            // Takes no room, so that the cards stay where they are.
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: line, width: _flashDelta != 0 ? 2 : 1),
            ),
            child: cards,
          ),
        ),
      ),
    );
  }
}

/// Where the cards of a [LifeArea] and their number are.
class _LifeLayout {
  factory _LifeLayout(Size area, {required int count, required bool isMine}) {
    // The words grow with the box, as those on a card do.
    final scale = (area.width / 68).clamp(0.8, 2.2);
    final inside = (Offset.zero & area).deflate(_edge);
    final lineHeight = 22 * scale;
    final besideWidth = 20 * scale;
    double widthIn(double width, double height) =>
        math.min(width, height / BoardCardTile.ratio / _usualHeight);
    // On a line of its own, the number takes away height. Beside the cards, it
    // takes away width. The better place is the one that leaves larger cards.
    final below = widthIn(inside.width, inside.height - lineHeight);
    final beside = widthIn(inside.width - besideWidth - _edge, inside.height);
    final isBeside = beside > below;

    final cardWidth = isBeside ? beside : below;
    final cardHeight = cardWidth * BoardCardTile.ratio;
    final room = isBeside ? inside.height : inside.height - lineHeight;
    return _LifeLayout._(
      scale: scale,
      isBeside: isBeside,
      isMine: isMine,
      // The number is on the owner's side, away from the middle of the table.
      label: isBeside
          ? Rect.fromLTRB(
              inside.left,
              inside.top,
              inside.right - cardWidth - _edge,
              inside.bottom,
            )
          : Rect.fromLTWH(
              inside.left,
              isMine ? inside.bottom - lineHeight : inside.top,
              inside.width,
              lineHeight,
            ),
      // The bottom card stays where it is when the top one is taken.
      bottomCard: Rect.fromLTWH(
        isBeside ? inside.right - cardWidth : inside.center.dx - cardWidth / 2,
        isMine ? inside.top + room - cardHeight : inside.bottom - room,
        cardWidth,
        cardHeight,
      ),
      step: (room - cardHeight) / (math.max(count, _usual) - 1),
      count: count,
    );
  }

  const _LifeLayout._({
    required this.scale,
    required this.isBeside,
    required this.isMine,
    required this.label,
    required this.bottomCard,
    required this.step,
    required this.count,
  });

  static const _edge = 3.0;

  /// So many cards lie as far apart as there is room. More lie closer.
  static const _usual = 5;

  /// How high [_usual] cards are at least, in heights of one card.
  static const _usualHeight = 1 + (_usual - 1) * 0.16;

  final double scale;

  /// Whether the number is beside the cards, and not on a line of its own.
  final bool isBeside;
  final bool isMine;
  final Rect label;
  final Rect bottomCard;

  /// How much of a card can be seen below the next one.
  final double step;
  final int count;

  /// Where the card [index] is, counted from the top one.
  Rect cardAt(int index) =>
      bottomCard.translate(0, (count - 1 - index) * (isMine ? -step : step));

  /// Which of the cards [among] can be seen closest to the height [y].
  int closestTo(double y, List<int> among) {
    double distance(int index) {
      final Rect(:top, :bottom) = cardAt(index);
      final (from, to) = index == 0
          ? (top, bottom)
          : isMine
          ? (bottom - step, bottom)
          : (top, top + step);
      return math.max(0, math.max(from - y, y - to));
    }

    return among.reduce((a, b) => distance(b) < distance(a) ? b : a);
  }
}

class const _LifeCount({
  required final String label,
  required final int count,
  required final bool isBeside,
  required final double scale,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    return FittedBox(
      fit: .scaleDown,
      child: Flex(
        direction: isBeside ? .vertical : .horizontal,
        mainAxisSize: .min,
        spacing: isBeside ? 2 : 4 * scale,
        children: [
          Text(
            label,
            textScaler: .linear(scale),
            style: texts.tiny.copyWith(color: colors.inkSoft, height: 1.1),
          ),
          Text(
            '$count',
            key: const ValueKey('corsair_life_count'),
            textScaler: .linear(scale),
            style: texts.name.copyWith(
              fontSize: isBeside ? 22 : 20,
              height: 1,
              color: colors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
