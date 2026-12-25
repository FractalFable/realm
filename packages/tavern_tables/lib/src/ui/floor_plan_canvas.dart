import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/floor_plan_cubit.dart';

/// The plan of one zone, with tables to drag. Needs a [FloorPlanCubit] above
/// it.
///
/// It fills the width, but the smallest table stays large enough for a finger,
/// so on a phone it scrolls sideways.
class FloorPlanCanvas extends StatelessWidget {
  /// Creates the canvas.
  const FloorPlanCanvas({super.key});

  static const _minCell = 48 / minTableSize;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<FloorPlanCubit>();
    final state = context.watch<FloorPlanCubit>().state;
    final colors = Theme.of(context).colorScheme;
    final selected = state.selected;
    final tables = state.placed.entries.toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = max(
          _minCell,
          min(
            constraints.maxWidth / planColumns,
            constraints.maxHeight / planRows,
          ),
        );
        return SingleChildScrollView(
          scrollDirection: .horizontal,
          child: SizedBox(
            width: cell * planColumns,
            height: cell * planRows,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('tavern_tables_plan_floor'),
                    excludeFromSemantics: true,
                    onTap: () => cubit.select(null),
                    child: CustomPaint(
                      painter: _GridPainter(
                        cell: cell,
                        floor: colors.surfaceContainerLow,
                        lines: colors.outlineVariant,
                      ),
                    ),
                  ),
                ),
                // The chosen one is on top, in case tables overlap.
                for (final onTop in [false, true])
                  for (final MapEntry(key: table, value: spot) in tables)
                    if ((table.id == selected?.id) == onTop)
                      Positioned(
                        key: ValueKey('spot ${table.id}'),
                        left: spot.x * cell,
                        top: spot.y * cell,
                        width: spot.width * cell,
                        height: spot.height * cell,
                        child: _PlanTable(
                          table: table,
                          spot: spot,
                          cell: cell,
                          isSelected: onTop,
                        ),
                      ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlanTable extends StatefulWidget {
  const _PlanTable({
    required this.table,
    required this.spot,
    required this.cell,
    required this.isSelected,
  });

  final TableDto table;
  final TableSpot spot;
  final double cell;
  final bool isSelected;

  @override
  State<_PlanTable> createState() => _PlanTableState();
}

class _PlanTableState extends State<_PlanTable> {
  TableSpot? _dragStart;
  Offset _dragged = .zero;

  /// Not [_PlanTable.spot]: more than one move can come before the next frame.
  TableSpot? get _spotNow =>
      context.read<FloorPlanCubit>().state.placed[widget.table];

  void _put(TableSpot spot) =>
      context.read<FloorPlanCubit>().put(widget.table, spot);

  void _select() => context.read<FloorPlanCubit>().select(widget.table);

  void _drag(DragUpdateDetails details) {
    final start = _dragStart;
    if (start == null) {
      return;
    }
    _dragged += details.delta;
    final spot = widget.spot.copyWith(
      x: start.x + (_dragged.dx / widget.cell).round(),
      y: start.y + (_dragged.dy / widget.cell).round(),
    );
    if (spot.onPlan != _spotNow) {
      _put(spot);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final spot = _spotNow;
    if (event is KeyUpEvent || spot == null) {
      return .ignored;
    }
    final moved = switch (event.logicalKey) {
      .arrowLeft => spot.copyWith(x: spot.x - 1),
      .arrowRight => spot.copyWith(x: spot.x + 1),
      .arrowUp => spot.copyWith(y: spot.y - 1),
      .arrowDown => spot.copyWith(y: spot.y + 1),
      _ => null,
    };
    if (moved == null) {
      return .ignored;
    }
    _put(moved);
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final id = 'tavern_tables_spot_${widget.table.id}';
    // In one, so that the keyboard also gets here while a screen reader is on.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        button: true,
        selected: widget.isSelected,
        label: widget.table.name,
        onTap: _select,
        child: Focus(
          onKeyEvent: _onKey,
          onFocusChange: (hasFocus) {
            if (hasFocus) {
              _select();
            }
          },
          child: Builder(
            builder: (context) => RawGestureDetector(
              key: ValueKey(id),
              excludeFromSemantics: true,
              gestures: {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (tap) => tap.onTap = () {
                        Focus.of(context).requestFocus();
                        _select();
                      },
                    ),
                PanGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
                      // Two fingers on a trackpad scroll.
                      () => PanGestureRecognizer(
                        supportedDevices: {...PointerDeviceKind.values}
                          ..remove(PointerDeviceKind.trackpad),
                      ),
                      (pan) => pan
                        ..dragStartBehavior = .down
                        // Sooner than the page starts to scroll, which would
                        // otherwise win.
                        ..gestureSettings = const DeviceGestureSettings(
                          touchSlop: 4,
                        )
                        ..onStart = (_) {
                          _dragStart = widget.spot;
                          _dragged = .zero;
                          Focus.of(context).requestFocus();
                          _select();
                        }
                        ..onUpdate = _drag
                        ..onEnd = (_) {
                          _dragStart = null;
                        }
                        ..onCancel = () {
                          _dragStart = null;
                        },
                    ),
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: Container(
                  margin: const EdgeInsets.all(2),
                  padding: const EdgeInsets.all(2),
                  alignment: .center,
                  decoration: ShapeDecoration(
                    color: widget.isSelected
                        ? colors.primary
                        : colors.secondaryContainer,
                    shape: switch (widget.spot.shape) {
                      .rectangle => RoundedRectangleBorder(
                        borderRadius: .circular(6),
                        side: BorderSide(color: colors.outline),
                      ),
                      .round => OvalBorder(
                        side: BorderSide(color: colors.outline),
                      ),
                    },
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      widget.table.name,
                      maxLines: 2,
                      overflow: .ellipsis,
                      textAlign: .center,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: widget.isSelected
                            ? colors.onPrimary
                            : colors.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.cell,
    required this.floor,
    required this.lines,
  });

  final double cell;
  final Color floor;
  final Color lines;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = floor);
    final line = Paint()
      ..color = lines
      ..strokeWidth = 0.5;
    for (var x = 0; x <= planColumns; x++) {
      canvas.drawLine(Offset(x * cell, 0), Offset(x * cell, size.height), line);
    }
    for (var y = 0; y <= planRows; y++) {
      canvas.drawLine(Offset(0, y * cell), Offset(size.width, y * cell), line);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.cell != cell || old.floor != floor || old.lines != lines;
}
