import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// The floor plan of every zone as it is being drawn, and the zone on screen.
@immutable
final class FloorPlanState {
  /// Creates a state. [_spots] has every table, and [_unsure] the IDs of those
  /// that the server may have somewhere else by now.
  const FloorPlanState._(
    this._tables,
    this._spots,
    this._unsure, {
    required this.zone,
    required this.selected,
  });

  final List<TableDto> _tables;
  final Map<String, TableSpot?> _spots;
  final Set<String> _unsure;

  /// The zone on screen, or `null` for the tables without one.
  final String? zone;

  /// The table that the controls change, or `null` if none is chosen. It is on
  /// the plan of [zone].
  final TableDto? selected;

  /// Every zone, in the order to show them.
  List<String?> get zones => {for (final table in _tables) table.zone}.toList();

  /// Where each table of [zone] is that is on the plan.
  Map<TableDto, TableSpot> get placed => {
    for (final table in _tables)
      if (table.zone == zone) table: ?_spots[table.id],
  };

  /// The tables of [zone] that are not on the plan.
  List<TableDto> get unplaced => [
    for (final table in _tables)
      if (table.zone == zone && _spots[table.id] == null) table,
  ];

  /// What to save: the tables, in any zone, that are not where they were, or
  /// that a failed save may have moved.
  Map<String, TableSpot?> get changes => {
    for (final table in _tables)
      if (_spots[table.id] != table.spot || _unsure.contains(table.id))
        table.id: _spots[table.id],
  };
}

/// Draws the floor plan. Nothing is saved until someone sends the
/// [FloorPlanState.changes].
class FloorPlanCubit extends Cubit<FloorPlanState> {
  /// Starts with [tables] where they are, showing the first zone.
  FloorPlanCubit(List<TableDto> tables)
    : super(
        FloorPlanState._(
          tables,
          {for (final table in tables) table.id: table.spot},
          const {},
          zone: tables.firstOrNull?.zone,
          selected: null,
        ),
      );

  /// Shows another zone.
  void showZone(String? zone) => emit(
    FloorPlanState._(
      state._tables,
      state._spots,
      state._unsure,
      zone: zone,
      selected: null,
    ),
  );

  /// Chooses the table that the controls change, or none.
  void select(TableDto? table) => emit(
    FloorPlanState._(
      state._tables,
      state._spots,
      state._unsure,
      zone: state.zone,
      selected: table,
    ),
  );

  /// Puts [table] in the first gap, and chooses it.
  void place(TableDto table) =>
      _set(table, TableSpot.firstFree(state.placed.values));

  /// Puts [table] at [spot], or as near as the plan allows, and chooses it.
  void put(TableDto table, TableSpot spot) => _set(table, spot.onPlan);

  /// Takes [table] off the plan.
  void remove(TableDto table) => _set(table, null);

  /// Remembers that saving the changes to [ids] failed. The server may have
  /// saved them all the same, so they are sent again, also if a table goes back
  /// to where it was.
  void saveFailed(Iterable<String> ids) => emit(
    FloorPlanState._(
      state._tables,
      state._spots,
      {...state._unsure, ...ids},
      zone: state.zone,
      selected: state.selected,
    ),
  );

  void _set(TableDto table, TableSpot? spot) => emit(
    FloorPlanState._(
      state._tables,
      {...state._spots, table.id: spot},
      state._unsure,
      zone: state.zone,
      selected: spot == null ? null : table,
    ),
  );
}
