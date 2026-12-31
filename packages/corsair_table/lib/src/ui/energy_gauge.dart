import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'card_tile.dart';
import 'energy_pool.dart' show WheelNotches;
import 'table_effects.dart';
import 'wheel_listener.dart';

/// What a card would be with [amount] more Energy.
@immutable
class const EnergyStep({
  required final int amount,
  required final int power,

  /// The cards of the opponent for which this amount is just enough.
  final List<CardDefinition> beats = const [],

  /// Whether the card gets an ability with it that needs that much.
  final bool unlocks = false,
}) {
  /// Whether this amount does more than one less, apart from the power.
  bool get isBreakpoint => beats.isNotEmpty || unlocks;
}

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

/// Over a card, as large as it: filled up to [amount], with a line where each
/// breakpoint starts. Beside it is what each amount gives. That is on top of the
/// whole table, because a card at the edge of its board has no room for it there.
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
    overlayChildBuilder: (context, place) {
      final card = MatrixUtils.transformRect(
        place.childPaintTransform,
        Offset.zero & place.childSize,
      );
      final most = widget.steps.length;
      return ClickThrough(
        child: CustomSingleChildLayout(
          // The levels are as high as those on the card, where they fit.
          delegate: _BesideCard(card, below: _gaugePadding),
          child: _GaugePanel(
            step: widget.steps[widget.amount - 1],
            levels: SizedBox(
              height: math.max(card.height, most * _lowestWithText),
              child: _Levels(steps: widget.steps, amount: widget.amount),
            ),
          ),
        ),
      );
    },
    child: ClickThrough(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: _CardLevels(steps: widget.steps, amount: widget.amount),
      ),
    ),
  );
}

/// Over a card, as large as it: what it becomes with the Energy that the player
/// holds, in the place of its power.
class const EnergyResult({required final EnergyStep step, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ClickThrough(
      child: LayoutBuilder(
        builder: (context, card) => Align(
          alignment: .topRight,
          child: Container(
            key: const ValueKey('corsair_energy_result'),
            // Enough to cover the power, also on a small card.
            height: math.max(24, card.maxWidth * 0.25),
            padding: EdgeInsets.symmetric(
              horizontal: card.maxWidth * 0.05,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: colors.raised,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(12),
                bottomLeft: Radius.circular(12),
              ),
              border: Border.all(
                color: colors.brand,
                width: card.maxWidth < 100 ? 2 : 3,
              ),
            ),
            child: FittedBox(child: _Outcome(step: step)),
          ),
        ),
      ),
    );
  }
}

/// The levels on the card itself, which can still be seen below them.
class const _CardLevels({
  required final List<EnergyStep> steps,
  required final int amount,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The lighter green of the theme, because what is not reached is dark.
    final start = RealmStyle.of(context).brightness == .dark
        ? colors.leaf
        : colors.leafSoft;
    return Column(
      children: [
        for (final step in steps.reversed)
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: step.amount <= amount
                    ? colors.brand.withValues(alpha: 0.55)
                    : const Color(0x99000000),
                // Below the first one is the edge of the card.
                border: step.amount == 1
                    ? null
                    : Border(
                        bottom: step.isBreakpoint
                            ? BorderSide(color: start, width: 3)
                            : const BorderSide(color: Color(0x80FFFFFF)),
                      ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );
  }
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

/// The lowest level that has room for its power and what it is enough for.
const _lowestWithText = 24.0;

const _gaugePadding = 8.0;

/// The [levels] with what [step] gives above them, and a [button] below.
class const _GaugePanel({
  required final EnergyStep step,
  required final Widget levels,
  final Widget? button,
  super.key,
}) extends StatelessWidget {
  static const _width = 148.0;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: _panel(context),
    child: SizedBox(
      width: _width,
      child: Padding(
        padding: const EdgeInsets.all(_gaugePadding),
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
            Flexible(child: levels),
            ?button,
          ],
        ),
      ),
    ),
  );
}

/// One bar for each amount, the lowest one below, filled up to [amount]. The
/// breakpoints stand out: they have a line around them, their power, and what
/// they are just enough for.
class const _Levels({
  required final List<EnergyStep> steps,
  required final int amount,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = box.maxHeight / steps.length;
      final hasText = height >= _lowestWithText;
      final gap = height < 12 ? 1.0 : 3.0;
      final mark = hasText ? math.min<double>(height - gap - 4, 30) : 26.0;
      // Marks that are too close to each other are side by side.
      final marks = <Widget>[];
      var row = 0;
      var last = double.negativeInfinity;
      for (final step in steps) {
        if (!step.isBreakpoint) continue;
        final middle = (step.amount - 0.5) * height - (hasText ? gap / 2 : 0);
        row = !hasText && middle - last < mark && row < 2 ? row + 1 : 0;
        last = middle;
        marks.add(
          Positioned(
            right: 4 + row * (mark + 2),
            bottom: (middle - mark / 2).clamp(
              0,
              math.max(0, box.maxHeight - mark),
            ),
            child: Row(
              spacing: 2,
              children: [
                if (step.unlocks && hasText)
                  Icon(
                    RealmIcons.sparkle,
                    size: math.min(mark, 22),
                    color: step.amount <= amount
                        ? context.colors.onBrand
                        : context.colors.onLeafSoft,
                  )
                else if (step.unlocks && step.beats.isEmpty)
                  _Mark(
                    card: null,
                    size: mark,
                    isReached: step.amount <= amount,
                  ),
                if (step.beats.firstOrNull case final card?)
                  _Mark(
                    card: card,
                    more: step.beats.length - 1,
                    size: mark,
                    isReached: step.amount <= amount,
                  ),
              ],
            ),
          ),
        );
      }
      return Stack(
        children: [
          Column(
            children: [
              for (final step in steps.reversed)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: gap),
                    child: _Level(
                      key: ValueKey('corsair_energy_level_${step.amount}'),
                      step: step,
                      height: height,
                      isReached: step.amount <= amount,
                      isChosen: step.amount == amount,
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

/// The bar of one amount.
class const _Level({
  required final EnergyStep step,
  required final double height,
  required final bool isReached,
  required final bool isChosen,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final EnergyStep(:amount, :power, :isBreakpoint) = step;
    final hasText = height >= _lowestWithText;
    final style = context.texts.tiny.copyWith(
      fontSize: height >= _lowestWithText ? 15 : 12,
      height: 1,
      fontWeight: .w700,
      color: isReached
          ? colors.onBrand
          : isBreakpoint
          ? colors.onLeafSoft
          : colors.inkSoft,
    );
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 90),
      width: double.infinity,
      alignment: .centerLeft,
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: isReached
            ? colors.brand
            : isBreakpoint
            ? colors.leafSoft
            : colors.sunken,
        borderRadius: BorderRadius.circular(math.min(6, height / 3)),
      ),
      foregroundDecoration: isBreakpoint && hasText
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(math.min(6, height / 3)),
              border: Border.all(color: colors.leaf, width: 2),
            )
          : null,
      // Where the bars are narrow, only some have a number.
      child: height >= 17 || amount % 5 == 0 || isChosen
          ? OverflowBox(
              maxHeight: 24,
              alignment: .centerLeft,
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: Text(
                      '$amount',
                      textScaler: .noScaling,
                      softWrap: false,
                      style: style,
                    ),
                  ),
                  if (hasText && (isBreakpoint || isChosen))
                    Text(
                      '$power',
                      textScaler: .noScaling,
                      style: style.copyWith(fontWeight: .w800),
                    ),
                ],
              ),
            )
          : null,
    );
  }
}

/// The face of a card that can be beaten, or a sign for an ability.
class const _Mark({
  required final CardDefinition? card,
  required final double size,
  required final bool isReached,
  final int more = 0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final icon = Icon(
      card == null ? RealmIcons.sparkle : RealmIcons.sword,
      size: size * 0.6,
      color: colors.ink,
    );
    return Stack(
      clipBehavior: .none,
      children: [
        Container(
          width: size,
          height: size,
          clipBehavior: .antiAlias,
          foregroundDecoration: BoxDecoration(
            shape: .circle,
            border: Border.all(
              color: isReached ? colors.surface : colors.leaf,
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
  final _focus = FocusNode(debugLabel: 'EnergyGauge');
  final _wheel = WheelNotches();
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
    return WheelListener(
      onWheel: (event) {
        if (event.scrollDelta.dy == 0) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          final notch = _wheel.count(event);
          if (notch != 0) _set(_amount + notch);
        });
      },
      child: _GaugePanel(
        key: const ValueKey('corsair_energy_gauge'),
        step: step,
        levels: SizedBox(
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
                // Two fingers on a touchpad are a wheel here.
                supportedDevices: {...PointerDeviceKind.values}
                  ..remove(PointerDeviceKind.trackpad),
                onTapDown: (tap) => _set(_levelAt(tap.globalPosition)),
                onTapUp: (tap) {
                  if (tap.kind == .mouse) _give();
                },
                onVerticalDragUpdate: (drag) =>
                    _set(_levelAt(drag.globalPosition)),
                child: KeyedSubtree(
                  key: _levels,
                  child: _Levels(steps: widget.steps, amount: _amount),
                ),
              ),
            ),
          ),
        ),
        button: Semantics(
          identifier: 'corsair_give_energy',
          child: RealmButton(
            key: const ValueKey('corsair_give_energy'),
            onPressed: _give,
            child: Text('Give $_amount'),
          ),
        ),
      ),
    );
  }
}

/// Right of the card, or left of it where there is no room, and upwards from its
/// lower edge, or from [below] that.
class _BesideCard(final Rect card, {final double below = 0})
    extends SingleChildLayoutDelegate {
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
      (card.bottom + below - childSize.height).clamp(
        8,
        math.max(8, size.height - childSize.height - 8),
      ),
    );
  }

  @override
  bool shouldRelayout(_BesideCard oldDelegate) =>
      card != oldDelegate.card || below != oldDelegate.below;
}
