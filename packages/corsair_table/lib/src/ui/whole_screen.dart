import 'package:flutter/widgets.dart';

/// The screen that the app is on. Whoever only watches a match can have all of
/// it for the table.
///
/// It notifies when [isFilled] changes, also when the player has changed it
/// elsewhere, such as with Esc in a browser.
abstract interface class WholeScreen implements Listenable {
  /// Whether nothing else is on the screen.
  bool get isFilled;

  /// Fills the screen until it is called again with [isFilled] off. Where that
  /// is not possible, as on an iPhone, nothing happens.
  Future<void> fill({required bool isFilled});
}

/// Gives [screen] to the tables in [child]. Without one, a table only fills the
/// page.
class const WholeScreenScope({
  required final WholeScreen? screen,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The screen around [context], if there is one.
  static WholeScreen? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WholeScreenScope>()?.screen;

  @override
  bool updateShouldNotify(WholeScreenScope oldWidget) =>
      oldWidget.screen != screen;
}
