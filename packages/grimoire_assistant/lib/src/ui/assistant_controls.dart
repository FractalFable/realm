import 'package:flutter/widgets.dart';
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_ui/realm_ui.dart';

import '../repositories/ai_choice.dart';

/// Gives a control its key, and the same name for tests in a browser.
Widget assistantControl(String name, Widget Function(Key key) build) {
  final id = 'grimoire_ai_$name';
  return Semantics(identifier: id, child: build(ValueKey(id)));
}

/// [text] with a capital letter in front.
String atStart(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Says why [access] gave nothing, and what to do about it. [pageOrigin] is the
/// address that a program on this device has to allow.
String explainProblem(
  LlmProblem problem,
  AiAccess access, {
  String? pageOrigin,
}) {
  final name = atStart(access.name);
  return switch (problem) {
    .key when access.key == null => '$name wants a key.',
    .key => '$name does not accept your key. Check it in the settings.',
    .request =>
      '$name did not take the request. Maybe it no longer has this model: '
          'choose another one in the settings.',
    .limit =>
      '$name says that your account has reached its limit, or has no money '
          'left.',
    .declined => '$name does not want to answer this.',
    .unreachable when access.provider == .thisDevice =>
      'The program with the model does not answer. Is it running, and may the '
          'browser reach this device?'
          '${pageOrigin == null ? '' : ' It must also allow this page. Ollama '
                    'does if it starts with OLLAMA_ORIGINS=$pageOrigin'}',
    .unreachable =>
      '$name cannot be reached. Check your connection. The service, and '
          'whoever runs this app, must also allow this page to ask it.',
    .cancelled => 'This was stopped.',
    .unavailable => '$name gave no answer. Try again in a moment.',
  };
}

/// Something that went wrong, for eyes and screen readers.
class ProblemText extends StatelessWidget {
  /// Creates the text.
  const ProblemText(this.text, {super.key});

  /// What went wrong.
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: RealmSelectableText(
      text,
      style: context.texts.body.copyWith(color: context.colors.danger),
    ),
  );
}
