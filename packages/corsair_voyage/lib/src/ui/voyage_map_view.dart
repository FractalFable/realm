import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'voyage_texts.dart';

/// The map of a sea, from the start at the top to the boss at the bottom.
class VoyageMapView extends StatefulWidget {
  /// Creates a [VoyageMapView].
  const VoyageMapView({
    required this.map,
    required this.run,
    required this.onSail,
    super.key,
  });

  /// The places and the ways between them.
  final VoyageMap map;

  /// Where the player is.
  final VoyageRun run;

  /// Goes to a place in the next row.
  final void Function(int column) onSail;

  @override
  State<VoyageMapView> createState() => _VoyageMapViewState();
}

class _VoyageMapViewState extends State<VoyageMapView> {
  static const double _rowHeight = 104;
  static const double _place = 60;

  final _next = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_next.currentContext case final context?) {
        Scrollable.ensureVisible(context, alignment: 0.35);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final VoyageMapView(:map, :run, :onSail) = widget;
    final nextRow = run.row + 1;
    final open = nextRow < VoyageMap.length
        ? map.nextFrom(nextRow, run.column)
        : const <int>[];
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text('Sea ${run.sea}', style: context.texts.title),
        ),
        Text(
          run.row < 0
              ? 'Choose where to go first. The boss waits at the end.'
              : 'Choose where to go next. The lines show the ways.',
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (context, constraints) => CustomPaint(
                painter: _Ways(
                  map: map,
                  row: run.row,
                  column: run.column,
                  rowHeight: _rowHeight,
                  place: _place,
                  color: context.colors.lineStrong,
                  openColor: context.colors.brand,
                ),
                child: Column(
                  children: [
                    for (final (row, places) in map.rows.indexed)
                      SizedBox(
                        key: row == nextRow ? _next : null,
                        height: _rowHeight,
                        child: Row(
                          crossAxisAlignment: .start,
                          children: [
                            for (final (column, place) in places.indexed)
                              Expanded(
                                child: _Place(
                                  name: 'corsair_voyage_place_${row}_$column',
                                  place: place,
                                  size: _place,
                                  isHere:
                                      row == run.row && column == run.column,
                                  isPast: row <= run.row,
                                  onPressed:
                                      row == nextRow && open.contains(column)
                                      ? () => onSail(column)
                                      : null,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Place extends StatelessWidget {
  const _Place({
    required this.name,
    required this.place,
    required this.size,
    required this.isHere,
    required this.isPast,
    required this.onPressed,
  });

  final String name;
  final VoyagePlace place;
  final double size;
  final bool isHere;
  final bool isPast;

  /// `null` if the player cannot go here now.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (:label, :icon) = placeText(place);
    final isOpen = onPressed != null;
    final (background, foreground, edge) = switch (place) {
      _ when isHere => (colors.leafSoft, colors.onLeafSoft, colors.leaf),
      _ when isOpen => (colors.brand, colors.onBrand, colors.brand),
      _ when isPast => (colors.ground, colors.inkSoft, colors.line),
      .boss => (colors.dangerSoft, colors.onDangerSoft, colors.danger),
      .elite => (colors.emberSoft, colors.onEmberSoft, colors.ember),
      _ => (colors.surface, colors.ink, colors.lineStrong),
    };
    final content = Column(
      mainAxisSize: .min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: background,
            borderRadius: Leaf.card,
            border: Border.all(color: edge, width: isOpen || isHere ? 2 : 1),
          ),
          child: Icon(
            isHere ? RealmIcons.sailboat : icon,
            color: foreground,
            size: 28,
          ),
        ),
        const SizedBox(height: 6),
        // The names stay on one line, however large the letters are.
        FittedBox(
          fit: .scaleDown,
          // On a ground of their own, because the ways pass behind them.
          child: ColoredBox(
            color: colors.ground,
            child: Padding(
              padding: const .symmetric(horizontal: 4),
              child: Text(
                isHere ? 'You are here' : label,
                style: context.texts.tiny.copyWith(
                  color: isOpen ? colors.ink : null,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return Align(
      alignment: .topCenter,
      child: Semantics(
        identifier: name,
        container: true,
        explicitChildNodes: !isOpen,
        child: isOpen
            ? RealmPressable(
                key: ValueKey(name),
                onPressed: onPressed,
                corners: Leaf.card,
                child: content,
              )
            : KeyedSubtree(key: ValueKey(name), child: content),
      ),
    );
  }
}

/// Draws the lines between the places.
class _Ways extends CustomPainter {
  const _Ways({
    required this.map,
    required this.row,
    required this.column,
    required this.rowHeight,
    required this.place,
    required this.color,
    required this.openColor,
  });

  final VoyageMap map;
  final int row;
  final int? column;
  final double rowHeight;
  final double place;
  final Color color;
  final Color openColor;

  @override
  void paint(Canvas canvas, Size size) {
    Offset center(int row, int column) => Offset(
      map.positionOf(row, column) * size.width,
      row * rowHeight + place / 2,
    );
    for (var to = 1; to < map.rows.length; to++) {
      for (var start = 0; start < map.rows[to - 1].length; start++) {
        for (var end = 0; end < map.rows[to].length; end++) {
          if (!map.isLinked(to, start, end)) {
            continue;
          }
          final isOpen = to == row + 1 && start == column;
          final paint = Paint()
            ..color = isOpen ? openColor : color
            ..strokeWidth = isOpen ? 3 : 1.5
            ..strokeCap = .round;
          final from = center(to - 1, start);
          final way = center(to, end) - from;
          // Dashes, which start and end outside of the places.
          final length = way.distance;
          final step = way / length;
          for (var at = place * 0.8; at < length - place * 0.6; at += 10) {
            canvas.drawLine(
              from + step * at,
              from + step * min(at + 5, length - place * 0.6),
              paint,
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Ways old) =>
      old.map != map ||
      old.row != row ||
      old.column != column ||
      old.color != color ||
      old.openColor != openColor;
}
