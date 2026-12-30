import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Paints [child] once and then only shows the result, while a page scrolls.
///
/// A browser draws all of a page again in each frame. For shapes with bent or
/// crossed edges it makes a new picture each time and sends it to the graphics
/// chip, which phones are slow at. This is for drawings that stand still; it
/// must not contain text or anything that changes by itself.
class StillPicture extends StatelessWidget {
  /// Creates a picture of [child].
  const StillPicture({
    required this.look,
    required this.child,
    super.key,
    this.isOn = kIsWeb,
  });

  /// All that decides what [child] looks like, except for its size. If it
  /// changes, [child] is painted again.
  final Object look;

  /// What is painted.
  final Widget child;

  /// Only browsers need it. Tests can turn it on.
  final bool isOn;

  static final _always = SnapshotController(allowSnapshotting: true);

  @override
  Widget build(BuildContext context) => isOn
      ? SnapshotWidget(
          key: ValueKey(look),
          controller: _always,
          autoresize: true,
          child: child,
        )
      : child;
}
