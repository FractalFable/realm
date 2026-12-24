import 'package:material_ui/material_ui.dart';

/// Gives a control the same name for tests and for the browser.
Widget control(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_bills_$id',
  child: build(ValueKey('tavern_bills_$id')),
);

/// A text that a screen reader says as soon as it shows up.
class LiveText extends StatelessWidget {
  /// Creates the text. It has the color of errors if [isError].
  const LiveText(this.text, {required this.id, super.key, this.isError = true});

  /// What to say.
  final String text;

  /// The end of its key.
  final String id;

  /// Whether something is wrong.
  final bool isError;

  @override
  Widget build(BuildContext context) => Semantics(
    // Else it can become a part of the heading above it, which browsers do not
    // read again.
    container: true,
    liveRegion: true,
    child: Text(
      text,
      key: ValueKey('tavern_bills_$id'),
      style: isError
          ? TextStyle(color: Theme.of(context).colorScheme.error)
          : null,
    ),
  );
}
