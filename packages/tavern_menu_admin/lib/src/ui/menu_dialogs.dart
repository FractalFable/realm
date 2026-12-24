import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'menu_admin_strings.dart';

/// Asks whether to delete [name], after saying in [text] what that does.
Future<bool> confirmDelete(
  BuildContext context, {
  required String name,
  required String text,
}) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = MenuAdminStrings.of(context);
      return AlertDialog(
        key: const ValueKey('tavern_menu_admin_delete_dialog'),
        scrollable: true,
        title: Text('${strings.delete}: $name'),
        content: Text(text),
        actions: [
          Semantics(
            identifier: 'tavern_menu_admin_cancel_button',
            child: TextButton(
              key: const ValueKey('tavern_menu_admin_cancel_button'),
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_menu_admin_confirm_button',
            child: FilledButton(
              key: const ValueKey('tavern_menu_admin_confirm_button'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.delete),
            ),
          ),
        ],
      );
    },
  );
  return isSure ?? false;
}

/// A form in a dialog. It stays open until the server has saved it, so that a
/// lost connection loses nobody's typing.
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
    if (result.isOk) {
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
    final strings = MenuAdminStrings.of(context);
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_menu_admin_save_dialog'),
        scrollable: true,
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            child: AbsorbPointer(
              absorbing: _isBusy,
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  ...widget.fields,
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.explain(error),
                        key: const ValueKey('tavern_menu_admin_error'),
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
        actions: [
          Semantics(
            identifier: 'tavern_menu_admin_cancel_button',
            child: TextButton(
              key: const ValueKey('tavern_menu_admin_cancel_button'),
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_menu_admin_save_button',
            child: FilledButton(
              key: const ValueKey('tavern_menu_admin_save_button'),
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
    : _others = {
        for (final MapEntry(:key, :value)
            in (text?.translations ?? const {}).entries)
          if (!_languages.contains(key)) key: value,
      },
      byLanguage = {
        for (final language in _languages)
          language: TextEditingController(text: text?.translations[language]),
      };

  static const _languages = ['en', 'sl'];

  /// Languages that this form does not show, such as from an import. They stay.
  final Map<String, String> _others;

  /// The controller for each language.
  final Map<String, TextEditingController> byLanguage;

  /// The text now, or `null` if there is none in any language.
  LocalizedText? get value {
    final translations = {
      for (final MapEntry(:key, value: controller) in byLanguage.entries)
        if (controller.text.trim() case final text when text.isNotEmpty)
          key: text,
      ..._others,
    };
    return translations.isEmpty ? null : LocalizedText(translations);
  }

  /// Releases the controllers.
  void dispose() {
    for (final controller in byLanguage.values) {
      controller.dispose();
    }
  }
}

/// The two fields for a name, which needs at least one language.
List<Widget> nameFields(MenuAdminStrings strings, TextEditors name) => [
  for (final (language, label) in [
    ('en', strings.nameEn),
    ('sl', strings.nameSl),
  ])
    MenuTextField(
      id: 'name_$language',
      label: label,
      controller: name.byLanguage[language]!,
      validator: (text) => switch (name.value) {
        null => strings.oneName,
        _ when text.trim().isEmpty => null,
        _ when !isMenuName(LocalizedText({language: text})) =>
          strings.invalidName,
        _ => null,
      },
    ),
];

/// A labelled text field with an identifier for tests.
class MenuTextField extends StatelessWidget {
  /// Creates a field that shows what [validator] says.
  const MenuTextField({
    required this.id,
    required this.label,
    required this.controller,
    required this.validator,
    this.maxLines = 1,
    this.keyboardType,
    this.suffix,
    super.key,
  });

  /// Ends the key and the identifier.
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

  /// Shown behind the text.
  final String? suffix;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_menu_admin_${id}_field',
    child: TextFormField(
      key: ValueKey('tavern_menu_admin_${id}_field'),
      controller: controller,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        suffixText: suffix,
        errorMaxLines: 3,
      ),
      validator: (text) => validator(text ?? ''),
    ),
  );
}

/// Sends the name of a category, and who makes the items in it.
typedef SendCategory = Future<ApiResult<void>> Function(
  LocalizedText name,
  PrepStation station,
);

/// Asks for the details of a category, and saves them with [send].
Future<void> editMenuCategory(
  BuildContext context, {
  required String title,
  required SendCategory send,
  MenuCategoryDto? current,
}) => showDialog(
  context: context,
  barrierDismissible: false, // A stray tap would lose what is typed.
  builder: (_) => _CategoryDialog(title: title, current: current, send: send),
);

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({
    required this.title,
    required this.current,
    required this.send,
  });

  final String title;
  final MenuCategoryDto? current;
  final SendCategory send;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditors(widget.current?.name);
  late PrepStation _station = widget.current?.station ?? .bar;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    return SaveDialog(
      title: widget.title,
      fields: [
        ...nameFields(strings, _name),
        Semantics(
          identifier: 'tavern_menu_admin_station_field',
          child: DropdownButtonFormField<PrepStation>(
            key: const ValueKey('tavern_menu_admin_station_field'),
            initialValue: _station,
            isExpanded: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: strings.station,
            ),
            items: [
              for (final station in PrepStation.values)
                DropdownMenuItem(
                  value: station,
                  child: Semantics(
                    identifier: 'tavern_menu_admin_station_${station.name}',
                    child: Text(switch (station) {
                      .bar => strings.bar,
                      .kitchen => strings.kitchen,
                    }),
                  ),
                ),
            ],
            onChanged: (station) => _station = station ?? _station,
          ),
        ),
      ],
      send: () => widget.send(_name.value!, _station),
    );
  }
}
