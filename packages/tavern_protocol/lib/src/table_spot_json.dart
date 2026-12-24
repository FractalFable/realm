import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Reads `spot`, or `null` if the table is not on the floor plan.
TableSpot? spotField(Map<String, Object?> json) =>
    switch (field<Map<String, Object?>?>(json, 'spot')) {
      null => null,
      final spot => TableSpot(
        x: field(spot, 'x'),
        y: field(spot, 'y'),
        width: field(spot, 'width'),
        height: field(spot, 'height'),
        shape: TableShape.fromName(field(spot, 'shape')),
      ),
    };

/// Serializes [spot], or gives `null` if there is none.
Map<String, Object?>? spotJson(TableSpot? spot) => spot == null
    ? null
    : {
        'x': spot.x,
        'y': spot.y,
        'width': spot.width,
        'height': spot.height,
        'shape': spot.shape.name,
      };
