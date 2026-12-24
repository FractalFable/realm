import 'package:material_ui/material_ui.dart';

/// Gives a control the same name for tests and for the browser.
Widget stockControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_stock_$id',
  child: build(ValueKey('tavern_stock_$id')),
);
