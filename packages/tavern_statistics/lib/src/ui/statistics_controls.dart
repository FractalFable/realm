import 'package:material_ui/material_ui.dart';

/// Gives a control the same name for tests and for the browser.
Widget statisticsControl(String id, Widget Function(Key key) build) =>
    Semantics(
      identifier: 'tavern_statistics_$id',
      child: build(ValueKey('tavern_statistics_$id')),
    );
