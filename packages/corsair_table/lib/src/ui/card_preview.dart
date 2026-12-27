import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'card_tile.dart';

/// A card and what it counts at the moment, for [CardPreview].
@immutable
class const PreviewedCard({
  required final CardDefinition definition,
  required final GameWords words,
  final int? power,
  final int? cost,
  final Set<CardKeyword> grantedKeywords = const {},
});

/// The picture of a card, large, with its name, its numbers, and all of its
/// text in letters that can be read.
class const CardPreview({
  required final PreviewedCard card,

  /// How wide the picture is.
  required final double artWidth,

  /// Puts the text beside the picture instead of below it.
  final bool wide = false,

  /// Buttons below the text.
  final Widget? actions,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    final PreviewedCard(:definition, :words, :power, :cost, :grantedKeywords) =
        card;
    final keywords = {...definition.keywords, ...grantedKeywords};
    final numbers = [
      if (cost ?? definition.cost case final cost?) 'Cost $cost',
      if (definition.type != .stage)
        if (power ?? definition.power case final power?) 'Power $power',
      if (definition.counter > 0) '${words.counter} +${definition.counter}',
      for (final keyword in keywords) cardKeywordLabel(keyword, words),
    ];
    final art = ClipRRect(
      borderRadius: BorderRadius.circular(artWidth * 0.05),
      child: SizedBox(
        width: artWidth,
        height: BoardCardTile.heightFor(artWidth),
        child: CardArt(card: definition),
      ),
    );
    final text = Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Text(
          definition.nameWithId,
          maxLines: 2,
          overflow: .ellipsis,
          style: texts.name,
        ),
        if (numbers.isNotEmpty)
          Text(
            numbers.join(' · '),
            style: texts.small.copyWith(color: colors.brand, fontWeight: .w700),
          ),
        if (definition.effectText.isNotEmpty)
          Text(
            definition.effectText,
            maxLines: wide ? 5 : 12,
            overflow: .ellipsis,
            style: wide ? texts.small.copyWith(color: colors.ink) : texts.body,
          ),
        if (definition.triggerText.isNotEmpty)
          Text(
            '[${words.trigger}] ${definition.triggerText}',
            maxLines: wide ? 2 : 5,
            overflow: .ellipsis,
            style: texts.small,
          ),
        if (actions case final actions?)
          Padding(padding: const EdgeInsets.only(top: 4), child: actions),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.lineStrong),
        boxShadow: [
          BoxShadow(
            color: colors.night.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: wide
            ? Row(
                crossAxisAlignment: .start,
                mainAxisSize: .min,
                spacing: 10,
                children: [
                  art,
                  Expanded(child: text),
                ],
              )
            : SizedBox(
                width: artWidth,
                child: Column(
                  crossAxisAlignment: .stretch,
                  mainAxisSize: .min,
                  spacing: 8,
                  children: [art, text],
                ),
              ),
      ),
    );
  }
}

/// Shows the card below the mouse pointer large, on the other side of the
/// table. Fingers have no pointer that rests: there, a long press does it.
class const CardPreviewHost({required final Widget child, super.key})
    extends StatefulWidget {
  /// How long the pointer rests on a card before it gets large.
  static const delay = Duration(milliseconds: 300);

  @override
  State<CardPreviewHost> createState() => _CardPreviewHostState();
}

class _CardPreviewHostState extends State<CardPreviewHost> {
  Timer? _timer;
  PreviewedCard? _card;
  bool _onLeft = false;

  void _enter(PreviewedCard card, Offset position) {
    _timer?.cancel();
    _timer = Timer(CardPreviewHost.delay, () {
      if (!mounted) return;
      final box = context.findRenderObject()! as RenderBox;
      setState(() {
        _card = card;
        _onLeft = box.globalToLocal(position).dx > box.size.width / 2;
      });
    });
  }

  void _leave() {
    _timer?.cancel();
    if (_card != null) setState(() => _card = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PreviewScope(
    state: this,
    child: Listener(
      onPointerDown: (_) => _leave(),
      child: Stack(
        children: [
          widget.child,
          if (_card case final card?)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: LayoutBuilder(
                    builder: (_, box) => Align(
                      alignment: _onLeft ? .centerLeft : .centerRight,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: CardPreview(
                          key: const ValueKey('corsair_card_preview'),
                          card: card,
                          artWidth: math.min(360, box.maxHeight * 0.4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class const _PreviewScope({
  required final _CardPreviewHostState state,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(_PreviewScope oldWidget) => state != oldWidget.state;
}

/// Tells the [CardPreviewHost] above when the mouse pointer is on [child].
class const PreviewOnHover({
  required final PreviewedCard card,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final host = context.getInheritedWidgetOfExactType<_PreviewScope>()?.state;
    return host == null
        ? child
        : MouseRegion(
            onEnter: (event) {
              if (event.kind == .mouse) host._enter(card, event.position);
            },
            onExit: (_) => host._leave(),
            child: child,
          );
  }
}
