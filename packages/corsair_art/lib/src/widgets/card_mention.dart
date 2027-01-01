import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// A part of a [TextWithCardNames], and the card that it names, if it names
/// one.
typedef CardTextPart = ({String text, CardDefinition? card});

/// Shows cards large that a screen only names.
///
/// The app gives one to the features, because they cannot see the widgets of
/// the table and the catalog.
abstract interface class CardInspector {
  /// Makes room for a large card on top of [page].
  Widget page(Widget page);

  /// Shows [card] large while the mouse pointer is on [child]. Where [opens], a
  /// tap shows all of it.
  Widget card(CardDefinition card, Widget child, {required bool opens});

  /// A text that shows a card large while the mouse pointer is on its name.
  Widget text(List<CardTextPart> parts, TextStyle style);
}

/// Gives the screens and dialogs below it a [CardInspector]. Without one, the
/// names of cards are only text.
class const CardInspectorScope({
  required final CardInspector inspector,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The inspector of the closest scope.
  static CardInspector? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<CardInspectorScope>()
      ?.inspector;

  @override
  bool updateShouldNotify(CardInspectorScope oldWidget) =>
      inspector != oldWidget.inspector;
}

/// Goes around a whole screen or dialog with [CardMention]s or
/// [TextWithCardNames] in it, because the large card needs room on top of it.
class const CardMentionPage({required final Widget child, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      CardInspectorScope.maybeOf(context)?.page(child) ?? child;
}

/// Something that stands for [card], such as a line with its name. The mouse
/// pointer shows the card large, and a tap all of it.
class const CardMention({
  /// Without one, as for a card that is not in the catalog, this is [child].
  required final CardDefinition? card,
  required final Widget child,

  /// Whether a tap shows all of the card. Not where it does something else.
  final bool opens = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      switch ((card, CardInspectorScope.maybeOf(context))) {
        (final card?, final inspector?) => inspector.card(
          card,
          child,
          opens: opens,
        ),
        _ => child,
      };
}

/// A sentence that names cards. The mouse pointer on a name shows its card
/// large.
class const TextWithCardNames(
  final List<CardTextPart> parts, {
  final TextStyle? style,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      CardInspectorScope.maybeOf(context)
          ?.text(parts, style ?? DefaultTextStyle.of(context).style) ??
      Text(parts.map((part) => part.text).join(), style: style);
}
