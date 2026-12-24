import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'integrations_strings.dart';
import 'key_forms.dart';

/// Asks for an API key and saves it with [send]. The dialog stays open until
/// that works, so that an error does not lose what was pasted. With a [form],
/// it asks for all of its fields.
Future<void> askApiKey(
  BuildContext context, {
  required String title,
  required bool isReplacing,
  required Future<ApiResult<Object?>> Function(String key) send,
  KeyForm? form,
}) => showDialog(
  context: context,
  barrierDismissible: false,
  builder: (_) => _KeyDialog(
    title: title,
    isReplacing: isReplacing,
    send: send,
    form: form,
  ),
);

/// Asks whether to delete a key, and deletes it with [send].
Future<void> confirmKeyDeletion(
  BuildContext context, {
  required String title,
  required Future<ApiResult<Object?>> Function() send,
}) => showDialog(
  context: context,
  builder: (_) => _KeyDialog(
    title: title,
    isReplacing: false,
    send: (_) => send(),
    isDeleting: true,
  ),
);

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({
    required this.title,
    required this.isReplacing,
    required this.send,
    this.isDeleting = false,
    this.form,
  });

  final String title;
  final bool isReplacing;
  final bool isDeleting;
  final KeyForm? form;
  final Future<ApiResult<Object?>> Function(String key) send;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _formKey = GlobalKey<FormState>();
  late final List<TextEditingController> _texts = [
    for (final _ in widget.form?.fields ?? const [null])
      TextEditingController(),
  ];
  bool _isTest = false;
  bool _isHidden = true;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    for (final text in _texts) {
      text.dispose();
    }
    super.dispose();
  }

  /// What was typed, as the one text that the server saves.
  String get _key => switch (widget.form) {
    null => _texts.single.text,
    KeyForm(:final name, :final testName) => ServiceKey(
      _isTest ? testName ?? name : name,
      [for (final text in _texts) text.text],
    ).encode(),
  };

  Future<void> _send() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return; // Busy: a second tap before the button was drawn as disabled.
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await widget.send(widget.isDeleting ? '' : _key);
    if (!mounted) {
      return;
    }
    // The app itself deals with errors about the session.
    final isDone = switch (result.errorOrNull?.code) {
      null || .unauthorized || .forbidden => true,
      _ => false,
    };
    if (!isDone) {
      setState(() {
        _isBusy = false;
        _error = result.errorOrNull;
      });
    } else if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.pop(context); // Unless the end of the session closed it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = IntegrationsStrings.of(context);
    final colors = Theme.of(context).colorScheme;
    final text = widget.isDeleting
        ? strings.deleteText
        : widget.isReplacing
        ? strings.replaceText
        : null;
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_integrations_dialog'),
        scrollable: true,
        title: Text(widget.title),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 16,
            children: [
              if (text != null) Text(text),
              if (!widget.isDeleting) ..._fields(strings),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    strings.explain(error),
                    style: TextStyle(color: colors.error),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          Semantics(
            identifier: 'tavern_integrations_cancel_button',
            child: TextButton(
              key: const ValueKey('tavern_integrations_cancel_button'),
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_integrations_confirm_button',
            child: FilledButton(
              key: const ValueKey('tavern_integrations_confirm_button'),
              onPressed: _isBusy ? null : _send,
              child: Text(
                _isBusy
                    ? strings.loading
                    : widget.isDeleting
                    ? strings.delete
                    : strings.save,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _fields(IntegrationsStrings strings) {
    final form = widget.form;
    if (form == null) {
      return [
        _field(
          strings,
          _texts.single,
          id: 'key',
          label: strings.key,
          autofocus: true,
          validator: (text) =>
              normalizeApiKey(text ?? '') == null ? strings.invalidKey : null,
          trailing: _showButton(strings),
        ),
      ];
    }
    return [
      Text('${strings.from} ${form.service}'),
      for (final (index, field) in form.fields.indexed)
        _field(
          strings,
          _texts[index],
          id: field.id,
          label: field.label(strings),
          isSecret: field.isSecret,
          autofocus: index == 0,
          validator: (text) => (text ?? '').trim().isEmpty
              ? strings.missing
              : normalizeApiKey(text!) == null
              ? strings.invalidKey
              : null,
          // One button for all of them.
          trailing: field == form.fields.lastWhere((field) => field.isSecret)
              ? _showButton(strings)
              : null,
        ),
      if (form.testName != null)
        Semantics(
          identifier: 'tavern_integrations_test_switch',
          child: SwitchListTile(
            key: const ValueKey('tavern_integrations_test_switch'),
            contentPadding: .zero,
            title: Text(strings.testAccount),
            value: _isTest,
            onChanged: _isBusy
                ? null
                : (value) => setState(() => _isTest = value),
          ),
        ),
    ];
  }

  Widget _field(
    IntegrationsStrings strings,
    TextEditingController text, {
    required String id,
    required String label,
    required bool autofocus,
    required FormFieldValidator<String> validator,
    bool isSecret = true,
    Widget? trailing,
  }) => Row(
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      Expanded(
        child: Semantics(
          identifier: 'tavern_integrations_${id}_field',
          child: TextFormField(
            key: ValueKey('tavern_integrations_${id}_field'),
            controller: text,
            enabled: !_isBusy,
            autofocus: autofocus,
            obscureText: isSecret && _isHidden,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: label,
              errorMaxLines: 3,
            ),
            validator: validator,
            onFieldSubmitted: (_) => _send(),
          ),
        ),
      ),
      ?trailing,
    ],
  );

  /// Next to the field and not in it, or a screen reader joins the two.
  Widget _showButton(IntegrationsStrings strings) => Semantics(
    identifier: 'tavern_integrations_show_button',
    child: IconButton(
      key: const ValueKey('tavern_integrations_show_button'),
      tooltip: _isHidden ? strings.show : strings.hide,
      icon: Icon(
        _isHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
      ),
      onPressed: () => setState(() => _isHidden = !_isHidden),
    ),
  );
}
