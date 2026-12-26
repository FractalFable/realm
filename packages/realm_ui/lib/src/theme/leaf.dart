import 'package:flutter/widgets.dart';

/// The shape of everything in Realm: two round corners and two that come to a
/// point, like a leaf.
abstract final class Leaf {
  /// The corners of a leaf whose round ones have the radius [size].
  static BorderRadius radius(double size) => .only(
    topLeft: .circular(size / 5),
    topRight: .circular(size),
    bottomLeft: .circular(size),
    bottomRight: .circular(size / 5),
  );

  /// Buttons and fields.
  static final control = radius(18);

  /// Chips, badges, and other small things.
  static final small = radius(12);

  /// Cards.
  static final card = radius(24);

  /// Dialogs and sheets.
  static final sheet = radius(32);

  /// [corners] as an outline, for what takes a [ShapeBorder].
  static RoundedRectangleBorder border(
    BorderRadius corners, {
    BorderSide side = .none,
  }) => RoundedRectangleBorder(borderRadius: corners, side: side);
}
