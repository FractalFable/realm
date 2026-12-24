import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'integrations_strings.dart';

/// Asks for an API key and saves it with [send]. The dialog stays open until
/// that works, so that an error does not lose what was pasted.
Future<void> askApiKey(
  BuildContext context, {
  required String title,
  required bool isReplacing,
  required Future<ApiResult<Object?>> Function(String key) send,
}) => showDialog(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      _KeyDialog(title: title, isReplacing: isReplacing, send: send),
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
  });

  final String title;
  final bool isReplacing;
  final bool isDeleting;
  final Future<ApiResult<Object?>> Function(String key) send;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _formKey = GlobalKey<FormState>();
  final _key = TextEditingController();
  bool _isHidden = true;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return; // Busy: a second tap before the button was drawn as disabled.
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await widget.send(_key.text);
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
              if (!widget.isDeleting) _field(strings),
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

  Widget _field(IntegrationsStrings strings) => Row(
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      Expanded(
        child: Semantics(
          identifier: 'tavern_integrations_key_field',
          child: TextFormField(
            key: const ValueKey('tavern_integrations_key_field'),
            controller: _key,
            enabled: !_isBusy,
            autofocus: true,
            obscureText: _isHidden,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: strings.key,
              errorMaxLines: 3,
            ),
            validator: (text) =>
                normalizeApiKey(text ?? '') == null ? strings.invalidKey : null,
            onFieldSubmitted: (_) => _send(),
          ),
        ),
      ),
      // Next to the field and not in it, or a screen reader joins the two.
      Semantics(
        identifier: 'tavern_integrations_show_button',
        child: IconButton(
          key: const ValueKey('tavern_integrations_show_button'),
          tooltip: _isHidden ? strings.show : strings.hide,
          icon: Icon(
            _isHidden
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
          onPressed: () => setState(() => _isHidden = !_isHidden),
        ),
      ),
    ],
  );
}
