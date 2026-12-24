import 'package:material_ui/material_ui.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget recipeControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_recipes_$id',
  child: build(ValueKey('tavern_recipes_$id')),
);
