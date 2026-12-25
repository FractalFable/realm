import 'package:material_ui/material_ui.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget checklistControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_checklists_$id',
  child: build(ValueKey('tavern_checklists_$id')),
);

/// Shows [text] at the bottom, instead of what was there.
void say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));
