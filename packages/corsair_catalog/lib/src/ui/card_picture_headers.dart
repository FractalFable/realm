import 'package:flutter/widgets.dart';

/// Says what to send along when a card's picture is fetched.
///
/// A server can show its pictures only to players. A browser says itself who is
/// signed in, but an app of its own has to.
class const CardPictureHeaders({
  /// The headers for an address, or `null` for none.
  required final Map<String, String>? Function(Uri url) headersFor,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The headers for the picture at [url].
  static Map<String, String>? of(BuildContext context, Uri url) => context
      .dependOnInheritedWidgetOfExactType<CardPictureHeaders>()
      ?.headersFor(url);

  @override
  bool updateShouldNotify(CardPictureHeaders oldWidget) =>
      headersFor != oldWidget.headersFor;
}
