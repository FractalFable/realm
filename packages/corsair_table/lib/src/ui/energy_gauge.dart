import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'card_tile.dart';
import 'table_effects.dart';

/// What a card would be with [amount] more Energy.
@immutable
class const EnergyStep({
  required final int amount,
  required final int power,

  /// The cards of the opponent for which this amount is just enough.
  final List<CardDefinition> beats = const [],

  /// Whether the card gets an ability with it that needs that much.
  final bool unlocks = false,
});

/// Each amount of active Energy that [card] of [seat] can get, from 1 on.
/// [targets] are the cards that it can attack.
List<EnergyStep> energySteps(
  ProjectedGameState state,
  CardCatalog catalog, {
  required PlayerSeat seat,
  required CardInstance card,
  required Set<String> targets,
}) {
  final needs = {
    for (final ability in catalog.require(card.cardId).abilities)
      ability.energyRequired,
  };
  final open = {...targets};
  // Without any, it is enough for some of them already.
  (int, List<CardDefinition>) given(int amount) {
    final view = amount == 0
        ? state
        : state.ifGiven(seat, card.instanceId, amount);
    final power = view.effectivePower(
      seat,
      view.findInPlay(card.instanceId)?.$2 ?? card,
      catalog,
    );
    final beaten = [
      for (final id in open)
        if (view.findInPlay(id) case (final owner, final target)
            when power >= view.effectivePower(owner, target, catalog))
          target,
    ];
    open.removeAll([for (final target in beaten) target.instanceId]);
    return (
      power,
      [for (final target in beaten) catalog.require(target.cardId)],
    );
  }

  given(0);
  final most = state.boardOf(seat).activeEnergy;
  return [
    for (var amount = 1; amount <= most; amount++)
      if (given(amount) case (final power, final beats))
        EnergyStep(
          amount: amount,
          power: power,
          beats: beats,
          unlocks: needs.contains(card.attachedEnergy + amount),
        ),
  ];
}

/// Over a card, as large as it: filled up to [amount], with the power it gets
/// above it. The power is on top of the whole table, because a card at the edge
/// of its board has no room for it there.
class const EnergyFill({
  required final List<EnergyStep> steps,
  required final int amount,
  required final GameWords words,
  super.key,
}) extends StatefulWidget {
  @override
  State<EnergyFill> createState() => _EnergyFillState();
}

class _EnergyFillState extends State<EnergyFill> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: (context, place) => IgnorePointer(
      child: CustomSingleChildLayout(
        delegate: _AboveCard(
          MatrixUtils.transformRect(
            place.childPaintTransform,
            Offset.zero & place.childSize,
          ),
        ),
        child: DecoratedBox(
          decoration: _panel(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: FittedBox(
              fit: .scaleDown,
              child: _Outcome(step: widget.steps[widget.amount - 1]),
            ),
          ),
        ),
      ),
    ),
    child: IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: _Levels(
          steps: widget.steps,
          amount: widget.amount,
          isOverCard: true,
        ),
      ),
    ),
  );
}

/// Centered above [card], but never beyond the edges of the page.
class const _AboveCard(final Rect card) extends SingleChildLayoutDelegate {
  static const _gap = 4.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_gap));

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (card.center.dx - childSize.width / 2).clamp(
      _gap,
      math.max(_gap, size.width - childSize.width - _gap),
    ),
    math.max(_gap, card.top - childSize.height - _gap),
  );

  @override
  bool shouldRelayout(_AboveCard oldDelegate) => card != oldDelegate.card;
}

BoxDecoration _panel(BuildContext context) {
  final colors = context.colors;
  return BoxDecoration(
    color: colors.raised,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: colors.brand, width: 1.5),
    boxShadow: [
      BoxShadow(
        color: colors.night.withValues(alpha: 0.35),
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
    ],
  );
}

/// The amount, and the power that comes of it.
class const _Outcome({required final EnergyStep step}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = context.texts.name.copyWith(
      fontSize: 22,
      height: 1.2,
      fontWeight: .w800,
      color: context.colors.ink,
    );
    return Row(
      key: const ValueKey('corsair_energy_outcome'),
      mainAxisSize: .min,
      spacing: 8,
      children: [
        Text(
          '+${step.amount}',
          style: style.copyWith(color: context.colors.brand),
        ),
        Text('${step.power}', style: style),
      ],
    );
  }
}

/// One bar for each amount, the lowest one below, filled up to [amount]. Beside
/// some of them is what they are just enough for.
class const _Levels({
  required final List<EnergyStep> steps,
  required final int amount,

  /// So that the card can be seen below it.
  final bool isOverCard = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final step = box.maxHeight / steps.length;
        final gap = step < 12 || isOverCard ? 1.0 : 3.0;
        final mark = math.min(
          math.max(step - gap, 26).toDouble(),
          math.min<double>(40, box.maxWidth * 0.45),
        );
        // Marks that are too close to each other are side by side.
        final marks = <Widget>[];
        var row = 0;
        var last = double.negativeInfinity;
        for (final EnergyStep(:amount, :beats, :unlocks) in steps) {
          if (beats.isEmpty && !unlocks) continue;
          final height = (amount - 0.5) * step;
          row = height - last < mark && row < 2 ? row + 1 : 0;
          last = height;
          marks.add(
            Positioned(
              right: 4 + row * (mark + 2),
              bottom: (height - mark / 2).clamp(
                0,
                math.max(0, box.maxHeight - mark),
              ),
              child: _Mark(
                card: beats.firstOrNull,
                more: beats.length - 1,
                size: mark,
                isReached: amount <= this.amount,
              ),
            ),
          );
        }
        return Stack(
          children: [
            Column(
              children: [
                for (final EnergyStep(:amount) in steps.reversed)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: gap),
                      child: AnimatedContainer(
                        key: ValueKey('corsair_energy_level_$amount'),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 90),
                        width: double.infinity,
                        alignment: .centerLeft,
                        padding: const EdgeInsets.only(left: 8),
                        decoration: BoxDecoration(
                          color: amount <= this.amount
                              ? colors.brand.withValues(
                                  alpha: isOverCard ? 0.6 : 1,
                                )
                              : isOverCard
                              ? const Color(0x4D000000)
                              : colors.sunken,
                          borderRadius: BorderRadius.circular(
                            math.min(6, step / 3),
                          ),
                        ),
                        // Where the bars are narrow, only some have a number, and
                        // the text of a card stays free of them.
                        child:
                            !isOverCard &&
                                (step >= 17 ||
                                    amount % 5 == 0 ||
                                    amount == this.amount)
                            ? OverflowBox(
                                maxHeight: 24,
                                alignment: .centerLeft,
                                child: Text(
                                  '$amount',
                                  textScaler: .noScaling,
                                  style: context.texts.tiny.copyWith(
                                    fontSize: step >= 26 ? 15 : 12,
                                    height: 1,
                                    fontWeight: .w700,
                                    color: amount <= this.amount
                                        ? colors.onBrand
                                        : colors.inkSoft,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
            ...marks,
          ],
        );
      },
    );
  }
}

/// The face of a card that can be beaten, or a sign for an ability.
class const _Mark({
  required final CardDefinition? card,
  required final int more,
  required final double size,
  required final bool isReached,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final icon = Icon(
      card == null ? RealmIcons.sparkle : RealmIcons.sword,
      size: size * 0.6,
      color: colors.ink,
    );
    return Opacity(
      opacity: isReached ? 1 : 0.75,
      child: Stack(
        clipBehavior: .none,
        children: [
          Container(
            width: size,
            height: size,
            clipBehavior: .antiAlias,
            foregroundDecoration: BoxDecoration(
              shape: .circle,
              border: Border.all(
                color: isReached ? colors.leaf : colors.lineStrong,
                width: 2.5,
              ),
            ),
            decoration: BoxDecoration(shape: .circle, color: colors.surface),
            child: switch (card) {
              // The upper half of its picture, where a face mostly is.
              final card? => OverflowBox(
                alignment: const Alignment(0, -0.55),
                maxWidth: size * 1.3,
                maxHeight: size * 1.3 * BoardCardTile.ratio,
                child: CardArt(
                  card: card,
                  fallback: Center(child: icon),
                ),
              ),
              null => Center(child: icon),
            },
          ),
          if (more > 0)
            Positioned(
              right: -2,
              bottom: -2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(
                    '+$more',
                    textScaler: .noScaling,
                    style: context.texts.tiny.copyWith(
                      fontSize: 10,
                      height: 1.1,
                      color: colors.ink,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Beside the card at [place]: a stack of all Energy that it can get, to point
/// at how much of it. A click gives that much. A finger is not that exact, so it
/// slides, and a button gives it.
class const EnergyGauge({
  required final TablePlace place,
  required final List<EnergyStep> steps,
  required final CardDefinition card,
  required final GameWords words,
  required final ValueChanged<int> onGive,
  super.key,
}) extends StatefulWidget {
  @override
  State<EnergyGauge> createState() => _EnergyGaugeState();
}

class _EnergyGaugeState extends State<EnergyGauge> {
  static const _width = 128.0;

  final _focus = FocusNode(debugLabel: 'EnergyGauge');
  final _levels = GlobalKey();

  /// What was chosen with a finger, the wheel, or a key.
  int _chosen = 1;

  /// What the mouse is on. It only counts there: on its way out, the pointer
  /// crosses other levels.
  int? _pointed;

  int get _amount => (_pointed ?? _chosen).clamp(1, widget.steps.length);

  /// The digits that belong to one number, and until when more can follow.
  int _typed = 0;
  final _typing = Stopwatch();
  static const _pause = Duration(milliseconds: 900);

  Listenable? _scrolls;

  /// Where the card is, once that is known.
  Rect? _place;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scrolls = tableScrollsOf(context);
    if (scrolls == _scrolls) return;
    _scrolls?.removeListener(_findSoon);
    _scrolls = scrolls?..addListener(_findSoon);
  }

  @override
  void dispose() {
    _scrolls?.removeListener(_findSoon);
    _focus.dispose();
    super.dispose();
  }

  void _findSoon() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _find())
      ..ensureVisualUpdate();
  }

  void _find() {
    if (!mounted) return;
    final place = pageRectOf(context, widget.place);
    final box = context.findRenderObject();
    if (place == null || box is! RenderBox) return;
    final here = box.globalToLocal(place.topLeft) & place.size;
    if (here != _place) setState(() => _place = here);
  }

  void _set(int amount) => setState(() {
    _chosen = amount.clamp(1, widget.steps.length);
    _pointed = null;
  });

  int _levelAt(Offset page) {
    final box = _levels.currentContext!.findRenderObject()! as RenderBox;
    final fromBelow = 1 - box.globalToLocal(page).dy / box.size.height;
    return (fromBelow * widget.steps.length).ceil().clamp(
      1,
      widget.steps.length,
    );
  }

  /// `1` and then `5` is 15, if there is that much.
  void _type(int digit) {
    final goesOn = _typing.isRunning && _typing.elapsed < _pause;
    final joined = goesOn ? _typed * 10 + digit : digit;
    _typed = joined <= widget.steps.length ? joined : digit;
    _typing
      ..reset()
      ..start();
    if (_typed > 0) _set(_typed);
  }

  void _give() => widget.onGive(_amount);

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final digit = int.tryParse(event.character ?? '');
    switch (event.logicalKey) {
      case .arrowUp || .arrowRight:
        _set(_amount + 1);
      case .arrowDown || .arrowLeft:
        _set(_amount - 1);
      // Not the end of the turn, which the same key is elsewhere.
      case .enter || .numpadEnter || .space:
        if (event is KeyDownEvent) _give();
      case _ when digit != null:
        if (event is KeyDownEvent) _type(digit);
      case _:
        return .ignored;
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _find());
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, page) => switch (_place) {
          null => const SizedBox.expand(),
          final place => CustomSingleChildLayout(
            delegate: _BesideCard(place),
            child: _gauge(context, place, page.maxHeight),
          ),
        },
      ),
    );
  }

  Widget _gauge(BuildContext context, Rect place, double room) {
    final most = widget.steps.length;
    final step = widget.steps[_amount - 1];
    final energy = widget.words.energy;
    // As high as the card, unless a finger could then not tell them apart.
    final height = math.min<double>(
      most * (place.height / most).clamp(28, 52).toDouble(),
      math.max(60, room - 130),
    );
    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
        GestureBinding.instance.pointerSignalResolver.register(
          event,
          (_) => _set(_amount - event.scrollDelta.dy.sign.toInt()),
        );
      },
      child: DecoratedBox(
        key: const ValueKey('corsair_energy_gauge'),
        decoration: _panel(context),
        child: SizedBox(
          width: _width,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              spacing: 6,
              children: [
                SizedBox(
                  height: 28,
                  child: FittedBox(
                    fit: .scaleDown,
                    child: _Outcome(step: step),
                  ),
                ),
                Flexible(
                  child: SizedBox(
                    height: height,
                    child: Semantics(
                      identifier: 'corsair_energy_slider',
                      label: '$energy for ${widget.card.nameWithId}',
                      slider: true,
                      value: '$_amount, ${step.power} power',
                      increasedValue: '${math.min(most, _amount + 1)}',
                      decreasedValue: '${math.max(1, _amount - 1)}',
                      onIncrease: () => _set(_amount + 1),
                      onDecrease: () => _set(_amount - 1),
                      excludeSemantics: true,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onHover: (event) {
                          final level = _levelAt(event.position);
                          if (level == _pointed) return;
                          setState(() => _pointed = level);
                        },
                        onExit: (_) => setState(() => _pointed = null),
                        child: GestureDetector(
                          behavior: .opaque,
                          onTapDown: (tap) =>
                              _set(_levelAt(tap.globalPosition)),
                          onTapUp: (tap) {
                            if (tap.kind == .mouse) _give();
                          },
                          onVerticalDragUpdate: (drag) =>
                              _set(_levelAt(drag.globalPosition)),
                          child: KeyedSubtree(
                            key: _levels,
                            child: _Levels(
                              steps: widget.steps,
                              amount: _amount,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Semantics(
                  identifier: 'corsair_give_energy',
                  child: RealmButton(
                    key: const ValueKey('corsair_give_energy'),
                    onPressed: _give,
                    child: Text('Give $_amount'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Right of the card, or left of it where there is no room, and upwards from its
/// lower edge.
class _BesideCard(final Rect card) extends SingleChildLayoutDelegate {
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(8));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = card.right + 6;
    final left = right + childSize.width + 8 <= size.width
        ? right
        : card.left - 6 - childSize.width;
    return Offset(
      left.clamp(8, math.max(8, size.width - childSize.width - 8)),
      (card.bottom - childSize.height).clamp(
        8,
        math.max(8, size.height - childSize.height - 8),
      ),
    );
  }

  @override
  bool shouldRelayout(_BesideCard oldDelegate) => card != oldDelegate.card;
}
