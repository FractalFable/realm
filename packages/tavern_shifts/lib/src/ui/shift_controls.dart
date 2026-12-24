import 'package:material_ui/material_ui.dart';

/// Gives a control the same name for tests and for the browser.
Widget shiftControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_shifts_$id',
  child: build(ValueKey('tavern_shifts_$id')),
);

/// Shows [text] at the bottom, instead of what was there.
void sayShiftText(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));
