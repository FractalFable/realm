import 'package:material_ui/material_ui.dart';

import 'trivia_host_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget triviaControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_trivia_host_$id',
  child: build(ValueKey('tavern_trivia_host_$id')),
);

/// Says [text] at the bottom of the screen, instead of what is there.
void say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Asks [title], after saying in [text] what the button called [action] does.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('tavern_trivia_host_confirm_dialog'),
      scrollable: true,
      title: Text(title),
      content: Text(text),
      actions: [
        triviaControl(
          'cancel_button',
          (key) => TextButton(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(TriviaHostStrings.of(context).cancel),
          ),
        ),
        triviaControl(
          'confirm_button',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

/// Something is on its way.
class TriviaLoading extends StatelessWidget {
  /// Creates the sign.
  const TriviaLoading({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: CircularProgressIndicator(
      semanticsLabel: TriviaHostStrings.of(context).loading,
    ),
  );
}

/// Says why something is not there, and offers to try again.
class TriviaFailure extends StatelessWidget {
  /// Creates a view with [text].
  const TriviaFailure({required this.text, required this.onRetry, super.key});

  /// What went wrong.
  final String text;

  /// Tries again.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: .min,
      spacing: 16,
      children: [
        Text(text, textAlign: .center),
        triviaControl(
          'retry_button',
          (key) => FilledButton(
            key: key,
            onPressed: onRetry,
            child: Text(TriviaHostStrings.of(context).retry),
          ),
        ),
      ],
    ),
  );
}
