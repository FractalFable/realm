import 'package:flutter/widgets.dart';

/// Gives a control the same name for tests and for the browser.
Widget entryControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_entry_$id',
  child: build(ValueKey('tavern_entry_$id')),
);
