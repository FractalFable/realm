import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/events_admin_cubit.dart';
import 'events_admin_controls.dart';
import 'events_admin_strings.dart';

/// A form in a dialog. It stays open until the server has saved it, so that a
/// lost connection loses nobody's typing. It closes too when the server no
/// longer accepts the person, because the app then takes them elsewhere.
class SaveDialog extends StatefulWidget {
  /// Creates a dialog with [fields].
  const SaveDialog({
    required this.title,
    required this.fields,
    required this.send,
    super.key,
  });

  /// What the form does.
  final String title;

  /// The form itself.
  final List<Widget> fields;

  /// Sends the form, which is valid now.
  final Future<ApiResult<void>> Function() send;

  @override
  State<SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends State<SaveDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _isBusy = false;
  ApiError? _error;

  Future<void> _save() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await widget.send();
    if (!mounted) {
      return;
    }
    // Someone who is no longer an admin has nothing to do here either.
    if (result.isOk || isRefusal(result.errorOrNull)) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _error = result.errorOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_events_admin_save_dialog'),
        scrollable: true,
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(
                absorbing: _isBusy,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    ...widget.fields,
                    if (error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          strings.explain(error),
                          key: const ValueKey('tavern_events_admin_error'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          eventsControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          eventsControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }
}

/// The English and the Slovenian version of a text, while someone edits it.
class TextEditors {
  /// Starts with [text].
  TextEditors(LocalizedText? text)
    : en = TextEditingController(text: text?.translations['en']),
      sl = TextEditingController(text: text?.translations['sl']);

  /// The English one.
  final TextEditingController en;

  /// The Slovenian one.
  final TextEditingController sl;

  /// The text now, or `null` if there is none in either language.
  LocalizedText? get value {
    final translations = {
      for (final (language, controller) in [('en', en), ('sl', sl)])
        if (controller.text.trim() case final text when text.isNotEmpty)
          language: text,
    };
    return translations.isEmpty ? null : LocalizedText(translations);
  }

  /// Releases the controllers.
  void dispose() {
    en.dispose();
    sl.dispose();
  }
}

/// The two fields for a title, which needs at least one language.
List<Widget> titleFields(EventsAdminStrings strings, TextEditors title) => [
  for (final (id, label, controller) in [
    ('title_en', strings.titleEn, title.en),
    ('title_sl', strings.titleSl, title.sl),
  ])
    EventsTextField(
      id: id,
      label: label,
      controller: controller,
      validator: (text) => title.value == null
          ? strings.oneTitle
          : _isBlankOr(isEventTitle, text)
          ? null
          : strings.invalidTitle,
    ),
];

/// The two fields for a description, which can stay empty.
List<Widget> descriptionFields(
  EventsAdminStrings strings,
  TextEditors description,
) => [
  for (final (id, label, controller) in [
    ('description_en', strings.descriptionEn, description.en),
    ('description_sl', strings.descriptionSl, description.sl),
  ])
    EventsTextField(
      id: id,
      label: label,
      controller: controller,
      maxLines: 6,
      validator: (text) => _isBlankOr(isEventDescription, text)
          ? null
          : strings.invalidDescription,
    ),
];

bool _isBlankOr(bool Function(LocalizedText text) isValid, String text) =>
    text.trim().isEmpty || isValid(LocalizedText({'en': text}));

/// A labelled text field with an identifier for tests.
class EventsTextField extends StatelessWidget {
  /// Creates a field that shows what [validator] says.
  const EventsTextField({
    required this.id,
    required this.label,
    required this.controller,
    required this.validator,
    this.maxLines = 1,
    this.keyboardType,
    super.key,
  });

  /// Starts the key and the identifier.
  final String id;

  /// What to enter.
  final String label;

  /// Holds the text.
  final TextEditingController controller;

  /// Says what is wrong with a text, if anything.
  final String? Function(String text) validator;

  /// How tall it can grow.
  final int maxLines;

  /// Which keyboard to show.
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) => eventsControl(
    '${id}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        errorMaxLines: 3,
      ),
      validator: (text) => validator(text ?? ''),
    ),
  );
}
