import 'dart:ui';

import 'package:web/web.dart';

/// Paints what the browser shows around the app in [color].
///
/// An iPhone draws the bar with the clock in the color of the page, and lets it
/// fade into the top of an app on the home screen. The page is white until
/// somebody paints it.
void paintPageGround(Color color) {
  int channel(double value) => (value * 255).round();
  final css =
      'rgb(${channel(color.r)}, ${channel(color.g)}, ${channel(color.b)})';
  (document.documentElement as HTMLElement?)?.style.backgroundColor = css;
  document.body?.style.backgroundColor = css;
}
