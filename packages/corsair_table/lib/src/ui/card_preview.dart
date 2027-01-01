import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';
import 'label_marks.dart';
import 'log_picture.dart';
import 'table_dialogs.dart';
import 'table_effects.dart';
import 'upgrade_notes.dart';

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

  /// Puts the text beside the picture instead of below it.
  final bool wide = false,

  /// How wide a text is that is there to be read: large, and all of it. Without
  /// one, it takes what is left, small and cut off.
  final double? readingWidth,

  /// Buttons below the text.
  final Widget? actions,
  super.key,
}) extends StatelessWidget {
  /// How thick the frame of a large picture is, in the color of the ring in the
  /// card that the mouse pointer is on.
  static const _frame = 5.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    final PreviewedCard(:definition, :words, :power, :cost, :grantedKeywords) =
        card;
    final printed = definition.changes?.before ?? definition;
    final nowCost = cost ?? definition.cost;
    final nowPower = power ?? definition.power;
    final newKeywords = {
      ...definition.keywords,
      ...grantedKeywords,
    }.difference(printed.ownKeywords);
    final changes = [
      if (nowCost != null && nowCost != printed.cost) 'Cost $nowCost',
      if (nowPower != null && nowPower != printed.power) 'Power $nowPower',
      for (final keyword in newKeywords) '+${cardKeywordLabel(keyword, words)}',
    ];
    final isReading = readingWidth != null;
    // It lies on top of other cards, which often have the same white edge.
    final frame = isReading ? _frame : 0.0;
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
    final reading = texts.body.copyWith(
      color: colors.ink,
      fontSize: 18,
      height: 1.35,
    );
    final text = Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: isReading ? 10 : 4,
      children: [
        Text(
          definition.nameWithId,
          maxLines: isReading ? null : 2,
          overflow: isReading ? null : .ellipsis,
          style: isReading ? texts.name.copyWith(fontSize: 21) : texts.name,
        ),
        if (definition.attributes.isNotEmpty)
          AttributeNames(
            definition.attributes,
            key: const ValueKey('corsair_preview_attributes'),
            style: isReading
                ? reading.copyWith(fontWeight: .w700)
                : texts.small.copyWith(color: colors.ink),
          ),
        if (changes.isNotEmpty)
          Text(
            changes.join(' · '),
            style: (isReading ? reading : texts.small).copyWith(
              color: colors.brand,
              fontWeight: .w700,
            ),
          ),
        if (isReading)
          for (final keyword in newKeywords)
            if (cardKeywordMeaning(keyword, words) case final meaning?)
              Text(meaning, style: reading.copyWith(color: colors.inkSoft)),
        if (isReading && definition.ownText.isNotEmpty)
          EffectText(definition.ownText, words: words, style: reading),
        if (!isReading && definition.effectText.isNotEmpty)
          BriefCardText(
            card: definition,
            words: words,
            maxLines: wide ? 5 : 12,
            style: wide ? texts.small.copyWith(color: colors.ink) : texts.body,
          ),
        if (definition.triggerText.isNotEmpty)
          TriggerText(
            definition.triggerText,
            words: words,
            maxLines: isReading ? null : (wide ? 2 : 5),
            style: isReading ? reading : texts.small,
          ),
        if (isReading && definition.upgradeNotes.isNotEmpty)
          Padding(
            padding: const .only(top: 4),
            child: UpgradeNotes(card: definition, words: words, style: reading),
          ),
        if (actions case final actions?)
          Padding(padding: const EdgeInsets.only(top: 4), child: actions),
      ],
    );
    final shadow = [
      BoxShadow(
        color: colors.night.withValues(alpha: 0.35),
        blurRadius: 24,
        offset: const Offset(0, 8),
      ),
    ];
    Widget onPanel(Widget child, {double padding = 10}) => DecoratedBox(
      decoration: BoxDecoration(
        color: colors.raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.lineStrong),
        boxShadow: shadow,
      ),
      child: Padding(padding: EdgeInsets.all(padding), child: child),
    );
    if (readingWidth case final width?) {
      final picture = art == null
          ? null
          : DecoratedBox(
              key: const ValueKey('corsair_preview_frame'),
              decoration: BoxDecoration(
                color: colors.brand,
                borderRadius: BorderRadius.circular(
                  math.max(10, artWidth! * 0.05) + frame,
                ),
                boxShadow: [
                  ...shadow,
                  // A line around it, for what has the color of the frame.
                  BoxShadow(color: colors.ground, spreadRadius: 2),
                ],
              ),
              child: Padding(padding: EdgeInsets.all(frame), child: art),
            );
      // The panel ends with the text, so that more of the table is in sight. A
      // very long text gets smaller, but none of it is cut off.
      final panel = FittedBox(
        fit: .scaleDown,
        alignment: .topLeft,
        child: SizedBox(width: width, child: onPanel(text, padding: 14)),
      );
      return wide
          ? Row(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              spacing: 8,
              children: [
                ?picture,
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: width,
                    maxHeight:
                        BoardCardTile.heightFor(artWidth ?? width) + 2 * frame,
                  ),
                  child: panel,
                ),
              ],
            )
          : Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              spacing: 8,
              children: [
                ?picture,
                Flexible(child: panel),
              ],
            );
    }
    return onPanel(
      wide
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
    );
  }
}

/// What the mouse pointer can be on to see a card large.
abstract interface class _Previewed {
  PreviewedCard get card;

  bool get mounted;

  /// What the large card has to leave in sight, as [host] sees it.
  Rect placeIn(RenderObject host);
}

/// Shows the card below the mouse pointer beside it, so large that all of it can
/// be read, and on top of everything. Fingers have no pointer that rests: there,
/// a long press does it.
class const CardPreviewHost({
  required final Widget child,

  /// Not while cards are there to be aimed at.
  final bool isEnabled = true,

  /// What else is on top of the table. When this changes, a card that is shown
  /// goes on top of it again: the last thing to open is the highest.
  final Object? above,
  super.key,
}) extends StatefulWidget {
  /// How long the pointer rests on a card before it gets large.
  static const delay = Duration(milliseconds: 300);

  /// The same for the next card, while one is large or has just been.
  static const nextDelay = Duration(milliseconds: 60);

  @override
  State<CardPreviewHost> createState() => _CardPreviewHostState();
}

class _CardPreviewHostState extends State<CardPreviewHost> {
  Timer? _timer;
  final _shown = ValueNotifier<({PreviewedCard card, Rect place})?>(null);

  /// Runs for as long as somebody goes from card to card.
  Timer? _reading;

  /// Whether something is being dragged, or about to be.
  bool _isPressed = false;

  /// Which one the pointer is on.
  _Previewed? _from;

  void _enter(_Previewed from) {
    _timer?.cancel();
    if (_isPressed || !widget.isEnabled) return;
    _from = from;
    final isNext = _shown.value != null || (_reading?.isActive ?? false);
    _timer = Timer(
      isNext ? CardPreviewHost.nextDelay : CardPreviewHost.delay,
      () {
        if (!mounted || !from.mounted) return;
        _shown.value = (card: from.card, place: _placeOf(from));
        _follow(from);
      },
    );
  }

  Rect _placeOf(_Previewed from) => from.placeIn(context.findRenderObject()!);

  /// Stays beside a card that still moves, such as one that opens in the hand.
  void _follow(_Previewed from) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final shown = _shown.value;
        if (!mounted || !from.mounted || _from != from || shown == null) return;
        final place = _placeOf(from);
        if (place != shown.place) {
          _shown.value = (card: shown.card, place: place);
        }
        _follow(from);
      });

  /// Another card has come to where the pointer is, such as on top of a trash.
  void _change(_Previewed from) {
    final shown = _shown.value;
    if (_from != from || shown == null) return;
    _shown.value = (card: from.card, place: shown.place);
  }

  void _leave() {
    _timer?.cancel();
    _from = null;
    if (_shown.value == null) return;
    _shown.value = null;
    _reading?.cancel();
    _reading = Timer(CardPreviewHost.delay, () {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _reading?.cancel();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PreviewScope(
    state: this,
    child: Listener(
      onPointerDown: (_) {
        _isPressed = true;
        _leave();
      },
      onPointerUp: (_) => _isPressed = false,
      onPointerCancel: (_) => _isPressed = false,
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: _shown,
              builder: (_, shown, _) => shown == null || !widget.isEnabled
                  ? const SizedBox.shrink()
                  // It comes after a panel, and so on top of it.
                  : AboveTableEffects(
                      key: ValueKey(widget.above),
                      child: ClickThrough(
                        child: ExcludeSemantics(
                          child: CustomSingleChildLayout(
                            delegate: _Beside(shown.place),
                            child: LayoutBuilder(
                              builder: (_, room) =>
                                  _large(shown.card, room.biggest),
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

  Widget _large(PreviewedCard card, Size room) {
    // Higher than two thirds of the page, nobody can read it any better.
    final height = math.min(620, math.max(240, room.height * 0.68));
    final isNarrow = room.width < 560;
    final width = math.min(
      math.min(height, room.height - 2 * CardPreview._frame) /
          BoardCardTile.ratio,
      // Room for a text beside it that is almost as wide.
      (room.width - 8 - 2 * CardPreview._frame) / 1.85,
    );
    return CardPreview(
      key: const ValueKey('corsair_card_preview'),
      card: card,
      artWidth: isNarrow ? math.min(300, room.width * 0.55) : width,
      wide: !isNarrow,
      readingWidth: isNarrow ? math.min(360, room.width) : width * 0.85,
    );
  }
}

/// Puts a large card beside the [place] of the small one, where more room is.
class _Beside(final Rect place) extends SingleChildLayoutDelegate {
  static const _gap = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(8));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final isRight = size.width - place.right >= place.left;
    final left = isRight
        ? place.right + _gap
        : place.left - _gap - childSize.width;
    return Offset(
      left.clamp(8, math.max(8, size.width - childSize.width - 8)),
      (place.center.dy - childSize.height / 2).clamp(
        8,
        math.max(8, size.height - childSize.height - 8),
      ),
    );
  }

  @override
  bool shouldRelayout(_Beside oldDelegate) => place != oldDelegate.place;
}

/// The place beside the table for the [card] that asks or that is chosen: only
/// its picture and its name. The mouse pointer or a tap makes it large.
class const DockedCardPreview({required final PreviewedCard card, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = context.texts.name;
      final nameHeight =
          MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16) * 2.8;
      final width = math.min(
        box.maxWidth,
        (box.maxHeight - nameHeight - 6) / BoardCardTile.ratio,
      );
      final PreviewedCard(:definition, :words) = card;
      final name = Text(
        definition.nameWithId,
        key: const ValueKey('corsair_docked_name'),
        maxLines: 2,
        overflow: .ellipsis,
        textAlign: .center,
        style: style,
      );
      return Align(
        alignment: .topCenter,
        child: PreviewOnHover(
          card: card,
          child: RealmPressable(
            key: const ValueKey('corsair_docked_card'),
            onPressed: () => unawaited(
              showCardInspectorDialog(
                context,
                definition: definition,
                words: words,
                effectivePower: card.power,
                effectiveCost: card.cost,
                grantedKeywords: card.grantedKeywords,
              ),
            ),
            child: Semantics(
              label: 'Inspect ${definition.nameWithId}',
              excludeSemantics: true,
              // Smaller than that, a picture says nothing.
              child: width < 80
                  ? box.maxHeight < nameHeight
                        ? const SizedBox.shrink()
                        : name
                  : Column(
                      mainAxisSize: .min,
                      spacing: 6,
                      children: [
                        LargeCard(
                          definition: definition,
                          words: words,
                          width: width,
                          cost: card.cost,
                          power: card.power,
                          grantedKeywords: card.grantedKeywords,
                        ),
                        name,
                      ],
                    ),
            ),
          ),
        ),
      );
    },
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
}) extends StatefulWidget {
  @override
  State<PreviewOnHover> createState() => _PreviewOnHoverState();
}

class _PreviewOnHoverState extends State<PreviewOnHover> implements _Previewed {
  @override
  PreviewedCard get card => widget.card;

  @override
  Rect placeIn(RenderObject host) {
    final box = context.findRenderObject()! as RenderBox;
    return MatrixUtils.transformRect(
      box.getTransformTo(host),
      Offset.zero & box.size,
    );
  }

  /// The host that shows this card, while the pointer is on it.
  _CardPreviewHostState? _shownBy;

  @override
  void didUpdateWidget(PreviewOnHover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shownBy case final host?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && host.mounted) host._change(this);
      });
    }
  }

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
              host._enter(this);
            },
            onExit: (_) {
              _shownBy = null;
              if (host._from == this) host._leave();
            },
            child: Listener(
              // A panel is not below the listener of the host.
              onPointerDown: (_) => host._leave(),
              child: widget.child,
            ),
          );
  }
}

/// A part of a [TextWithCards], and the card that it names, if it names one.
typedef TextPart = ({String text, TextStyle? style, NamedCard? card});

/// A card that a text names. All parts with the same one are one name.
class const NamedCard(
  final PreviewedCard card, {

  /// Whether its small picture stands in the text instead of its name.
  final bool isPicture = false,
});

/// A text that names cards, or shows small pictures of them. The
/// [CardPreviewHost] above shows the one whose name or picture the mouse pointer
/// is on.
class const TextWithCards({
  required final List<TextPart> parts,
  required final TextStyle style,

  /// How much room to the left of it has something that belongs to it, such as
  /// an icon, and stays in sight, too.
  final double iconRoom = 0,
  super.key,
}) extends StatefulWidget {
  @override
  State<TextWithCards> createState() => _TextWithCardsState();
}

class _TextWithCardsState extends State<TextWithCards> {
  _CardPreviewHostState? _host;

  /// The name that the pointer is on.
  _NameInText? _on;

  /// The one that the host was told about last.
  _NameInText? _told;

  void _enter(PointerEnterEvent event, NamedCard name) {
    if (event.kind != .mouse) return;
    final box = context.findRenderObject()! as RenderBox;
    _on = _NameInText(this, name, box.globalToLocal(event.position));
    _tellSoon();
  }

  void _exit() {
    _on = null;
    _tellSoon();
  }

  /// A name can have several parts, so the pointer can leave one and be on the
  /// next at once.
  void _tellSoon() => scheduleMicrotask(() {
    final host = _host;
    if (!mounted || host == null || !host.mounted) return;
    if (identical(_on?.name, _told?.name)) return;
    if (_told case final told? when host._from == told) host._leave();
    _told = _on;
    if (_on case final on?) host._enter(on);
  });

  @override
  void dispose() {
    if ((_host, _told) case (final host?, final told?)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (host.mounted && host._from == told) host._leave();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _host = context.getInheritedWidgetOfExactType<_PreviewScope>()?.state;
    return Text.rich(
      TextSpan(
        children: [
          for (final (:text, :style, :card) in widget.parts)
            if (card != null && card.isPicture)
              WidgetSpan(
                alignment: .middle,
                child: MouseRegion(
                  onEnter: (event) => _enter(event, card),
                  onExit: (_) => _exit(),
                  child: LogPicture(card: card.card),
                ),
              )
            else if (card == null || _host == null)
              TextSpan(text: text, style: style)
            else
              TextSpan(
                text: text,
                style: style,
                onEnter: (event) => _enter(event, card),
                onExit: (_) => _exit(),
              ),
        ],
      ),
      style: widget.style,
    );
  }
}

/// A [name] in a text, and where the pointer came onto it.
class const _NameInText(
  final _TextWithCardsState text,
  final NamedCard name,
  final Offset pointer,
) implements _Previewed {
  @override
  PreviewedCard get card => name.card;

  @override
  bool get mounted => text.mounted;

  /// Beside a narrow column of text, so that all of it stays in sight, and
  /// otherwise beside the pointer.
  @override
  Rect placeIn(RenderObject host) {
    final box = text.context.findRenderObject()! as RenderBox;
    final transform = box.getTransformTo(host);
    final all = MatrixUtils.transformRect(transform, Offset.zero & box.size);
    final at = MatrixUtils.transformPoint(transform, pointer);
    return all.width < (host as RenderBox).size.width / 2
        ? Rect.fromLTRB(
            all.left - text.widget.iconRoom,
            at.dy,
            all.right,
            at.dy,
          )
        : Rect.fromCenter(center: at, width: 24, height: 0);
  }
}
