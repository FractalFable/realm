import 'package:flutter/widgets.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/vault_cubit.dart';

/// What a [VaultForm] can ask for.
enum VaultField {
  /// The passphrase that opens the vault now.
  passphrase('Passphrase'),

  /// The key that the person wrote down.
  recoveryKey('Recovery key'),

  /// The passphrase that the vault is going to have.
  newPassphrase('New passphrase');

  const VaultField(this.label);

  /// What the field is called on the screen.
  final String label;
}

/// Asks for the secrets of a vault. They stay in the text fields, and are gone
/// with this widget.
class VaultForm extends StatefulWidget {
  /// Creates a form whose button says [submitLabel].
  const VaultForm({
    required this.title,
    required this.intro,
    required this.fields,
    required this.submitLabel,
    required this.onSubmit,
    super.key,
    this.isBusy = false,
    this.problem,
    this.other,
  });

  /// What the form is for.
  final String title;

  /// More about it.
  final String intro;

  /// What to ask for, from top to bottom.
  final List<VaultField> fields;

  /// Label of the button that sends the form.
  final String submitLabel;

  /// Gets what the person entered.
  final void Function(Map<VaultField, String> values) onSubmit;

  /// Whether the last try is still running.
  final bool isBusy;

  /// Why the last try was refused.
  final VaultProblem? problem;

  /// Another way out, below the button.
  final Widget? other;

  @override
  State<VaultForm> createState() => _VaultFormState();
}

class _VaultFormState extends State<VaultForm> {
  late final _inputs = {
    for (final field in widget.fields) field: TextEditingController(),
  };
  late final _focus = {for (final field in widget.fields) field: FocusNode()};
  bool _isVisible = false;

  /// Whether the person has changed something since they were refused.
  bool _isEdited = false;

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _submit() {
    setState(() => _isEdited = false);
    widget.onSubmit({
      for (final MapEntry(:key, :value) in _inputs.entries) key: value.text,
    });
  }

  void _next(VaultField field) {
    if (field == widget.fields.last) {
      _submit();
    } else {
      // Not the button that shows the text, which comes next otherwise.
      _focus[widget.fields[widget.fields.indexOf(field) + 1]]!.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _isEdited || widget.isBusy ? null : widget.problem;
    final field = problem == null ? null : _fieldOf(problem);
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        Semantics(
          header: true,
          child: Text(widget.title, style: context.texts.heading),
        ),
        Text(widget.intro),
        for (final each in widget.fields)
          _field(each, each == field ? _textOf(problem!) : null),
        if (problem != null && !widget.fields.contains(field))
          Semantics(
            liveRegion: true,
            child: Text(
              _textOf(problem),
              key: const ValueKey('grimoire_vault_error'),
              style: TextStyle(color: context.colors.danger),
            ),
          ),
        Semantics(
          identifier: 'grimoire_vault_submit_button',
          child: RealmButton(
            key: const ValueKey('grimoire_vault_submit_button'),
            onPressed: widget.isBusy ? null : _submit,
            child: widget.isBusy
                ? const SizedBox.square(
                    dimension: 20,
                    child: RealmSpinner(semanticsLabel: 'Working'),
                  )
                : Text(widget.submitLabel),
          ),
        ),
        ?widget.other,
      ],
    );
  }

  Widget _field(VaultField field, String? error) {
    final name = 'grimoire_vault_${field.name}_field';
    final isSecret = field != .recoveryKey;
    final toggleLabel = _isVisible ? 'Hide passphrase' : 'Show passphrase';
    return Semantics(
      identifier: name,
      child: RealmTextField(
        key: ValueKey(name),
        controller: _inputs[field],
        focusNode: _focus[field],
        enabled: !widget.isBusy,
        autofocus: field == widget.fields.first,
        autocorrect: false,
        enableSuggestions: false,
        // It is copied from paper, and has to be compared with it.
        obscureText: isSecret && !_isVisible,
        keyboardType: .visiblePassword,
        textCapitalization: isSecret ? .none : .characters,
        textInputAction: field == widget.fields.last ? .done : .next,
        onChanged: (_) => setState(() => _isEdited = true),
        onSubmitted: (_) => _next(field),
        error: error,
        label: field.label,
        hint: isSecret ? null : 'XXXX-XXXX-…',
        helper: field == .newPassphrase
            ? 'At least $minPasswordLength characters. '
                  'Several words are easy to remember.'
            : null,
        suffix: isSecret
            ? Semantics(
                identifier: '${name}_toggle',
                child: RealmIconButton(
                  key: ValueKey('${name}_toggle'),
                  tooltip: toggleLabel,
                  icon: Icon(_isVisible ? RealmIcons.eyeSlash : RealmIcons.eye),
                  onPressed: () => setState(() => _isVisible = !_isVisible),
                ),
              )
            : null,
      ),
    );
  }

  static VaultField? _fieldOf(VaultProblem problem) => switch (problem) {
    .wrongPassphrase => .passphrase,
    .wrongRecoveryKey => .recoveryKey,
    .tooShort || .tooLong || .tooCommon => .newPassphrase,
    .changedElsewhere || .unreachable || .unsure => null,
  };

  static String _textOf(VaultProblem problem) => switch (problem) {
    .wrongPassphrase => 'This passphrase does not open your notes.',
    .wrongRecoveryKey =>
      'This recovery key does not open your notes. Compare it with what you '
          'wrote down.',
    .tooShort => 'Use at least $minPasswordLength characters.',
    .tooLong => 'Use at most $maxPasswordLength characters.',
    .tooCommon => 'This passphrase is easy to guess. Pick another one.',
    .changedElsewhere =>
      'Your vault was changed on another device meanwhile. Try again.',
    .unreachable => 'We could not reach the server. Try again.',
    .unsure =>
      'The server did not answer, so this may have worked or not. Try again '
          'before you close this. Until it works, keep the old passphrase and '
          'the old recovery key too.',
  };
}
