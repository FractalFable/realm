import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'ability_labels.dart';
import 'card_tile.dart';
import 'table_effects.dart';

/// A card and what it counts at the moment, for [CardPreview].
@immutable
class const PreviewedCard({
  required final CardDefinition definition,
  required final GameWords words,
  final int? power,
  final int? cost,
  final Set<CardKeyword> grantedKeywords = const {},
});

/// The picture of a card, large, with its name, what has changed about it, and
/// all of its text in letters that can be read.
class const CardPreview({
  required final PreviewedCard card,

  /// How wide the picture is. Without one there is only the text.
  required final double? artWidth,

  /// Whether it lies on the page, and not above other things.
  final bool isFlat = false,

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
    final printed = definition.changes?.before ?? definition;
    final nowCost = cost ?? definition.cost;
    final nowPower = power ?? definition.power;
    final changes = [
      if (nowCost != null && nowCost != printed.cost) 'Cost $nowCost',
      if (nowPower != null && nowPower != printed.power) 'Power $nowPower',
      for (final keyword in {
        ...definition.keywords,
        ...grantedKeywords,
      }.difference(printed.keywords))
        '+${cardKeywordLabel(keyword, words)}',
    ];
    final art = switch (artWidth) {
      final width? => LargeCard(
        definition: definition,
        words: words,
        width: width,
        cost: cost,
        power: power,
        grantedKeywords: grantedKeywords,
      ),
      null => null,
    };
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
        if (changes.isNotEmpty)
          Text(
            changes.join(' · '),
            style: texts.small.copyWith(color: colors.brand, fontWeight: .w700),
          ),
        if (definition.effectText.isNotEmpty)
          Text(
            definition.effectText,
            maxLines: isFlat ? null : (wide ? 5 : 12),
            overflow: isFlat ? null : .ellipsis,
            style: wide ? texts.small.copyWith(color: colors.ink) : texts.body,
          ),
        if (definition.triggerText.isNotEmpty)
          Text(
            triggerTextOf(definition, words),
            maxLines: isFlat ? null : (wide ? 2 : 5),
            overflow: isFlat ? null : .ellipsis,
            style: texts.small,
          ),
        if (actions case final actions?)
          Padding(padding: const EdgeInsets.only(top: 4), child: actions),
      ],
    );
    if (isFlat) {
      return Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 8,
        children: [
          if (art != null) Center(child: art),
          text,
        ],
      );
    }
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
                  ?art,
                  Expanded(child: text),
                ],
              )
            : SizedBox(
                width: artWidth,
                child: Column(
                  crossAxisAlignment: .stretch,
                  mainAxisSize: .min,
                  spacing: 8,
                  children: [?art, text],
                ),
              ),
      ),
    );
  }
}

/// Shows the card below the mouse pointer large: in a [DockedCardPreview] below
/// it, or on the other side of the table. Fingers have no pointer that rests:
/// there, a long press does it.
class const CardPreviewHost({
  required final Widget child,

  /// Whether a [DockedCardPreview] shows it, so that nothing covers the table.
  final bool isDocked = false,
  super.key,
}) extends StatefulWidget {
  /// How long the pointer rests on a card before it gets large.
  static const delay = Duration(milliseconds: 300);

  /// The same, where it covers nothing.
  static const dockedDelay = Duration(milliseconds: 80);

  @override
  State<CardPreviewHost> createState() => _CardPreviewHostState();
}

class _CardPreviewHostState extends State<CardPreviewHost> {
  Timer? _timer;
  final _card = ValueNotifier<PreviewedCard?>(null);
  bool _onLeft = false;

  /// Which one the pointer is on.
  _PreviewOnHoverState? _from;

  void _enter(_PreviewOnHoverState from, Offset position) {
    _timer?.cancel();
    _from = from;
    final delay = widget.isDocked
        ? CardPreviewHost.dockedDelay
        : CardPreviewHost.delay;
    _timer = Timer(delay, () {
      if (!mounted || !from.mounted) return;
      final box = context.findRenderObject()! as RenderBox;
      _onLeft = box.globalToLocal(position).dx > box.size.width / 2;
      _card.value = from.widget.card;
    });
  }

  void _leave() {
    _timer?.cancel();
    _from = null;
    _card.value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _card.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PreviewScope(
    state: this,
    child: widget.isDocked
        ? widget.child
        : Listener(
            onPointerDown: (_) => _leave(),
            child: Stack(
              children: [
                Positioned.fill(child: widget.child),
                Positioned.fill(
                  child: ValueListenableBuilder(
                    valueListenable: _card,
                    builder: (_, card, _) => card == null
                        ? const SizedBox.shrink()
                        // It comes after a panel, and so on top of it.
                        : AboveTableEffects(
                            child: IgnorePointer(
                              child: ExcludeSemantics(child: _floating(card)),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
  );

  Widget _floating(PreviewedCard card) => LayoutBuilder(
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
  );
}

/// The place beside the table for the card below the mouse pointer, or for
/// [card] while there is none.
class const DockedCardPreview({
  required final PreviewedCard? card,

  /// Whether the picture of [card] gets all the room but a line for its name.
  final bool isPictureFirst = false,
  super.key,
}) extends StatelessWidget {
  /// How much room the text gets below the picture.
  static const _textHeight = 150.0;
  static const _nameHeight = 40.0;

  @override
  Widget build(BuildContext context) {
    final host = context.getInheritedWidgetOfExactType<_PreviewScope>()!.state;
    return ValueListenableBuilder(
      valueListenable: host._card,
      builder: (context, hovered, _) {
        final shown = hovered ?? card;
        if (shown == null) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, box) {
            // A small picture says nothing that is not on the table.
            final width = math.min(
              box.maxWidth,
              (box.maxHeight -
                      (isPictureFirst && hovered == null
                          ? _nameHeight
                          : _textHeight)) /
                  BoardCardTile.ratio,
            );
            return SingleChildScrollView(
              child: CardPreview(
                key: hovered == null
                    ? const ValueKey('corsair_docked_card')
                    : const ValueKey('corsair_card_preview'),
                card: shown,
                artWidth: width < 150 ? null : width,
                isFlat: true,
              ),
            );
          },
        );
      },
    );
  }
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
}) extends StatefulWidget {
  @override
  State<PreviewOnHover> createState() => _PreviewOnHoverState();
}

class _PreviewOnHoverState extends State<PreviewOnHover> {
  /// The host that shows this card, while the pointer is on it.
  _CardPreviewHostState? _shownBy;

  @override
  void dispose() {
    // A card that goes away, such as one that is played, gets no `onExit`.
    if (_shownBy case final host?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Another card may be below the pointer by now.
        if (host.mounted && host._from == this) host._leave();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = context.getInheritedWidgetOfExactType<_PreviewScope>()?.state;
    return host == null
        ? widget.child
        : MouseRegion(
            onEnter: (event) {
              if (event.kind != .mouse) return;
              _shownBy = host;
              host._enter(this, event.position);
            },
            onExit: (_) {
              _shownBy = null;
              if (host._from == this) host._leave();
            },
            child: Listener(
              // A panel is not below the listener of the host.
              onPointerDown: host.widget.isDocked ? null : (_) => host._leave(),
              child: widget.child,
            ),
          );
  }
}
