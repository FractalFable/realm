import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A control that tests find by [name], in Flutter by its key and in a browser
/// by its identifier.
Widget named(String name, Widget Function(Key key) build) =>
    Semantics(identifier: name, child: build(ValueKey(name)));

/// The kinds of button that a [NamedButton] can be, such as
/// [RealmButton.quiet].
typedef NamedButtonKind = RealmButton Function({
  required VoidCallback? onPressed,
  required Widget child,
  Key? key,
  Widget? icon,
});

/// A button that tests find by its [name]. See [named].
class const NamedButton({
  required final String name,
  required final String label,

  /// `null` turns it off.
  required final VoidCallback? onPressed,

  /// In front of the [label].
  final IconData? icon,

  /// If it is not that of the [label]. Not used while the button is off.
  final Color? iconColor,

  /// What it does in full, for a screen reader, if [label] is short.
  final String? semanticsLabel,

  /// How it looks.
  final NamedButtonKind kind = RealmButton.outline,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => named(
    name,
    (key) => kind(
      key: key,
      onPressed: onPressed,
      icon: icon == null
          ? null
          : Icon(icon, color: onPressed == null ? null : iconColor),
      child: Text(label, semanticsLabel: semanticsLabel),
    ),
  );
}
