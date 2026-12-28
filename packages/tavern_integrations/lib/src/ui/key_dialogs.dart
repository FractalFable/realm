import 'package:flutter/widgets.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import 'integrations_strings.dart';
import 'key_forms.dart';

/// Asks for an API key and saves it with [send]. The dialog stays open until
/// that works, so that an error does not lose what was pasted. With [forms], it
/// asks for all fields of one of them.
Future<void> askApiKey(
  BuildContext context, {
  required String title,
  required bool isReplacing,
  required Future<ApiResult<Object?>> Function(String key) send,
  List<KeyForm> forms = const [],
}) => showRealmDialog(
  context: context,
  canDismiss: false,
  builder: (_) => _KeyDialog(
    title: title,
    isReplacing: isReplacing,
    send: send,
    forms: forms,
  ),
);

/// Asks whether to delete a key, and deletes it with [send].
Future<void> confirmKeyDeletion(
  BuildContext context, {
  required String title,
  required Future<ApiResult<Object?>> Function() send,
}) => showRealmDialog(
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
    this.forms = const [],
  });

  final String title;
  final bool isReplacing;
  final bool isDeleting;
  final List<KeyForm> forms;
  final Future<ApiResult<Object?>> Function(String key) send;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _formKey = GlobalKey<FormState>();
  late KeyForm? _form = widget.forms.firstOrNull;

  /// What was typed into each form, so that a key goes only to its own service.
  late final Map<KeyForm?, List<TextEditingController>> _typed = {
    for (final form in widget.forms.isEmpty ? const [null] : widget.forms)
      form: [
        for (final _ in form?.fields ?? const [null]) TextEditingController(),
      ],
  };
  List<TextEditingController> get _texts => _typed[_form]!;
  bool _isTest = false;
  bool _isHidden = true;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    for (final text in _typed.values.expand((texts) => texts)) {
      text.dispose();
    }
    super.dispose();
  }

  /// What was typed, as the one text that the server saves.
  String get _key => switch (_form) {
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
    final colors = context.colors;
    final text = widget.isDeleting
        ? strings.deleteText
        : widget.isReplacing
        ? strings.replaceText
        : null;
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: RealmDialog(
        key: const ValueKey('tavern_integrations_dialog'),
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
                    style: TextStyle(color: colors.danger),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          Semantics(
            identifier: 'tavern_integrations_cancel_button',
            child: RealmButton.quiet(
              key: const ValueKey('tavern_integrations_cancel_button'),
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_integrations_confirm_button',
            child: RealmButton(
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
    final form = _form;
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
      if (widget.forms.length > 1) _serviceButton(form),
      Text('${strings.from} ${form.service}'),
      if (form.note case final note?) Text(note(strings)),
      for (final (index, field) in form.fields.indexed)
        _field(
          strings,
          _texts[index],
          // Or a field would keep the error of the one in the other form.
          key: ObjectKey(field),
          id: field.id,
          label: field.label(strings),
          isSecret: field.isSecret,
          autofocus: index == 0,
          validator: (text) => (text ?? '').trim().isEmpty
              ? strings.missing
              : field.check != null
              ? field.check!(strings, text!)
              : normalizeApiKey(text!) == null
              ? (field.isSecret ? strings.invalidKey : strings.invalidText)
              : null,
          // One button for all of them.
          trailing: field == form.fields.lastWhere((field) => field.isSecret)
              ? _showButton(strings)
              : null,
        ),
      if (form.testName != null)
        Semantics(
          identifier: 'tavern_integrations_test_switch',
          child: RealmSwitchTile(
            key: const ValueKey('tavern_integrations_test_switch'),
            padding: .zero,
            title: Text(strings.testAccount),
            value: _isTest,
            onChanged: _isBusy
                ? null
                : (value) => setState(() => _isTest = value),
          ),
        ),
    ];
  }

  Widget _serviceButton(KeyForm selected) => RealmSegments<KeyForm>(
    key: const ValueKey('tavern_integrations_service_button'),
    segments: [
      for (final form in widget.forms)
        RealmSegment(
          value: form,
          key: ValueKey('tavern_integrations_service_${form.name}'),
          identifier: 'tavern_integrations_service_${form.name}',
          child: Text(form.service),
        ),
    ],
    selected: selected,
    onSelected: _isBusy
        ? null
        : (forms) => setState(() {
            _form = forms;
            _error = null;
          }),
  );

  Widget _field(
    IntegrationsStrings strings,
    TextEditingController text, {
    required String id,
    required String label,
    required bool autofocus,
    required FormFieldValidator<String> validator,
    Key? key,
    bool isSecret = true,
    Widget? trailing,
  }) => Row(
    key: key,
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      Expanded(
        child: Semantics(
          identifier: 'tavern_integrations_${id}_field',
          child: RealmTextField(
            key: ValueKey('tavern_integrations_${id}_field'),
            controller: text,
            enabled: !_isBusy,
            autofocus: autofocus,
            obscureText: isSecret && _isHidden,
            autocorrect: false,
            enableSuggestions: false,
            label: label,
            validator: validator,
            onSubmitted: (_) => _send(),
          ),
        ),
      ),
      ?trailing,
    ],
  );

  /// Next to the field and not in it, or a screen reader joins the two.
  Widget _showButton(IntegrationsStrings strings) => Semantics(
    identifier: 'tavern_integrations_show_button',
    child: RealmIconButton(
      key: const ValueKey('tavern_integrations_show_button'),
      tooltip: _isHidden ? strings.show : strings.hide,
      icon: Icon(_isHidden ? RealmIcons.eye : RealmIcons.eyeSlash),
      onPressed: () => setState(() => _isHidden = !_isHidden),
    ),
  );
}
