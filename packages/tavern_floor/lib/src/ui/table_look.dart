import 'package:material_ui/material_ui.dart';

import '../floor_table.dart';

/// Whose guests call, who has an open bill, and who has neither, each with an
/// icon and colors of its own.
enum TableLook {
  /// Its guests want somebody to come.
  calling(Icons.room_service),

  /// Its guests have ordered.
  hasBill(Icons.receipt_long),

  /// Nothing to do there.
  free(null);

  const TableLook(this.icon);

  /// Says the same as the color, or `null` where there is nothing to say.
  final IconData? icon;

  /// How [table] looks. A call is more urgent than a bill.
  static TableLook of(FloorTable table) => table.calls.isNotEmpty
      ? calling
      : table.bill != null
      ? hasBill
      : free;

  /// The color of the table, and of what is written on it.
  (Color, Color) colors(ColorScheme scheme) => switch (this) {
    calling => (scheme.primary, scheme.onPrimary),
    hasBill => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    free => (scheme.surface, scheme.onSurface),
  };
}
