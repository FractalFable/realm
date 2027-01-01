import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_filters.dart';

/// Opens the filters of [name] where a page has no room to always show them.
class const FiltersChip({
  required final String name,
  required final bool isOpen,
  required final ValueChanged<bool> onChanged,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: '${name}_filters',
    child: RealmChip(
      key: ValueKey('${name}_filters'),
      selected: isOpen,
      onSelected: onChanged,
      icon: const Icon(RealmIcons.sliders),
      child: const Text('Filters'),
    ),
  );
}

/// How many cards the filters leave, and the way back to all of them.
class const FilterCount({
  required final String name,
  required final String text,

  /// `null` while all are there.
  required final VoidCallback? onShowAll,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    crossAxisAlignment: .center,
    children: [
      Text(text, key: ValueKey('${name}_shown'), style: context.texts.small),
      Semantics(
        identifier: '${name}_clear_filters',
        child: RealmButton.quiet(
          key: ValueKey('${name}_clear_filters'),
          onPressed: onShowAll,
          child: const Text('Show all'),
        ),
      ),
    ],
  );
}

/// What a dialog has in it that shows cards the player can filter. While they
/// do, it keeps its size, so that no filter moves away from the pointer.
class const FilteredCards({
  /// What the identifiers start with.
  required final String name,

  /// What is above the filters.
  required final List<Widget> above,

  /// All cards, also those that the filters hide.
  required final List<DeckRow> rows,
  required final GameWords words,
  required final DeckFilter filter,
  required final ValueChanged<DeckFilter> onChanged,

  /// Whether the filters are in sight.
  required final bool isOpen,

  /// How many cards are left of how many.
  required final String count,

  /// The cards that are left.
  required final List<Widget> cards,
  final double runSpacing = 8,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isFiltered = filter.isOn;
    final isOpen = this.isOpen && DeckFilters.tellApart(rows);
    Widget line({required bool isShown}) => FilterCount(
      name: name,
      text: isShown ? count : '',
      onShowAll: isShown ? () => onChanged(const {}) : null,
    );
    return _KeepsSize(
      until: (MediaQuery.sizeOf(context), isOpen, rows.length),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 10,
        children: [
          ...above,
          if (isOpen)
            DeckFilters(
              name: name,
              rows: rows,
              words: words,
              filter: filter,
              onChanged: onChanged,
            ),
          if (isFiltered) line(isShown: true),
          if (cards.isEmpty && isFiltered)
            const Text('No card fits all of these filters.')
          else
            Wrap(runSpacing: runSpacing, children: cards),
          // The room that the line above takes with the first filter.
          if (isOpen && !isFiltered)
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: line(isShown: false),
            ),
        ],
      ),
    );
  }
}

/// Gets larger with its child, but before [until] changes, it only gets smaller
/// by what is below the edge of the page that scrolls it. So nothing in sight
/// moves.
class const _KeepsSize({required final Object until, required super.child})
    extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderKeepsSize(until);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderKeepsSize renderObject,
  ) {
    final page = Scrollable.maybeOf(context)?.position;
    renderObject.update(
      until,
      below: page != null && page.hasContentDimensions ? page.extentAfter : 0,
    );
  }
}

class _RenderKeepsSize(var Object _until) extends RenderProxyBox {
  double _width = 0;
  double _least = 0;
  double _height = 0;

  void update(Object until, {required double below}) {
    if (until == _until) {
      _least = _height - below;
    } else {
      _until = until;
      _width = 0;
      _least = 0;
    }
    markNeedsLayout();
  }

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _width = math.max(_width, super.computeMaxIntrinsicWidth(height));

  Size _sizeFor(Size child, BoxConstraints constraints) =>
      constraints.constrain(Size(child.width, math.max(child.height, _least)));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeFor(super.computeDryLayout(constraints), constraints);

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    size = _sizeFor(child!.size, constraints);
    _height = size.height;
  }
}
