import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../floor_table.dart';
import 'floor_strings.dart';
import 'table_look.dart';

/// Draws the tables of one zone where they stand.
///
/// It shows only the part of the plan that has tables. The smallest table stays
/// large enough for a finger, so on a phone a large plan scrolls sideways.
class FloorPlanView extends StatelessWidget {
  /// Creates the plan. All [tables] need a spot, and there is at least one.
  const FloorPlanView({
    required this.tables,
    required this.selectedId,
    required this.height,
    required this.onSelect,
    super.key,
  });

  /// The tables to draw.
  final List<FloorTable> tables;

  /// The ID of the chosen table, or `null`.
  final String? selectedId;

  /// How high the plan can be without scrolling.
  final double height;

  /// Called with the table that somebody taps on.
  final ValueChanged<FloorTable> onSelect;

  static const _minCell = 48 / minTableSize;
  static const _maxCell = 48.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final spots = [for (final table in tables) table.table.spot!];
    // One cell of floor stays around them.
    final left = spots.map((spot) => spot.x).reduce(min) - 1;
    final top = spots.map((spot) => spot.y).reduce(min) - 1;
    final columns =
        spots.map((spot) => spot.x + spot.width).reduce(max) + 1 - left;
    final rows =
        spots.map((spot) => spot.y + spot.height).reduce(max) + 1 - top;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = min(
          constraints.maxWidth / columns,
          height / rows,
        ).clamp(_minCell, _maxCell);
        return Align(
          alignment: .topLeft,
          heightFactor: 1,
          child: SingleChildScrollView(
            scrollDirection: .horizontal,
            child: Container(
              width: cell * columns,
              height: cell * rows,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: .circular(12),
              ),
              child: Stack(
                children: [
                  for (final (index, table) in tables.indexed)
                    Positioned(
                      key: ValueKey('spot ${table.id}'),
                      left: (spots[index].x - left) * cell,
                      top: (spots[index].y - top) * cell,
                      width: spots[index].width * cell,
                      height: spots[index].height * cell,
                      child: TableTile(
                        table: table,
                        shape: spots[index].shape,
                        isSelected: table.id == selectedId,
                        onTap: () => onSelect(table),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One table, which fills the space it gets.
class TableTile extends StatelessWidget {
  /// Creates the tile.
  const TableTile({
    required this.table,
    required this.isSelected,
    required this.onTap,
    super.key,
    this.shape = .rectangle,
  });

  /// What to show.
  final FloorTable table;

  /// What the table looks like from above.
  final TableShape shape;

  /// Whether this is the chosen table.
  final bool isSelected;

  /// Called after a tap.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final look = TableLook.of(table);
    final (color, onColor) = look.colors(colorScheme);
    final side = BorderSide(
      color: isSelected ? colorScheme.onSurface : colorScheme.outline,
      width: isSelected ? 3 : 1,
    );
    final border = switch (shape) {
      .rectangle => RoundedRectangleBorder(
        borderRadius: .circular(6),
        side: side,
      ),
      .round => OvalBorder(side: side),
    };
    final id = 'tavern_floor_table_${table.id}';
    // In one, so that the keyboard also gets here while a screen reader is on.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        button: true,
        selected: isSelected,
        label: FloorStrings.of(context).describe(table),
        // The color is outside, or it would hide the ripple and the focus.
        child: Material(
          color: color,
          shape: border,
          child: InkWell(
            key: ValueKey(id),
            onTap: onTap,
            customBorder: border,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisAlignment: .center,
                  children: [
                    Flexible(child: _name(context, onColor)),
                    if (look.icon case final icon?)
                      Icon(icon, size: 16, color: onColor),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The name, cut off where it is too long. Large text gets smaller instead if
  /// the table has no room for it.
  Widget _name(BuildContext context, Color color) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: .scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              constraints.maxWidth *
              max(1, MediaQuery.textScalerOf(context).scale(14) / 14),
        ),
        child: Text(
          table.name,
          maxLines: 1,
          overflow: .ellipsis,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
        ),
      ),
    ),
  );
}
