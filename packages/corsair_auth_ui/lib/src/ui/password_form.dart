import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/password_form_cubit.dart';
import 'auth_validation.dart';

/// Asks for a new password, and for the current one if [asksCurrent].
///
/// The passwords stay in the text fields, and are gone with this widget.
class const PasswordForm({
  required final String submitLabel,

  /// Sends the passwords. The current one is empty unless [asksCurrent].
  required final Future<ApiResult<void>> Function(
    String currentPassword,
    String newPassword,
  )
  send,

  /// What to say about an error that belongs to no field.
  required final String Function(ApiError error) explain,

  /// Called once the server has accepted, also if this form is gone by then.
  required final VoidCallback onDone,
  required final String cancelLabel,
  required final VoidCallback onCancel,
  final bool asksCurrent = false,

  /// The address of the account, if known, which is not a good password.
  final String? email,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => PasswordFormCubit(),
    child: _Fields(form: this),
  );
}

class const _Fields({required final PasswordForm form}) extends StatefulWidget {
  @override
  State<_Fields> createState() => _FieldsState();
}

class _FieldsState extends State<_Fields> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _newFocus = FocusNode();
  bool _isVisible = false;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _newFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final PasswordForm(:send, :onDone) = widget.form;
    final (current, next) = (_current.text, _new.text);
    final isDone = await context.read<PasswordFormCubit>().submit(
      () => send(current, next),
    );
    if (isDone) {
      onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;
    final state = context.watch<PasswordFormCubit>().state;
    final isBusy = state is PasswordFormSending;
    final error = state is PasswordFormRefused ? state.error : null;
    final currentError = error?.fieldErrors['currentPassword'] == null
        ? null
        : 'This is not your current password.';
    final newError = switch (error?.fieldErrors) {
      {'newPassword': final problem} ||
      {'password': final problem} => explainPasswordProblem(
        PasswordProblem.values.asNameMap()[problem] ?? .tooCommon,
      ),
      _ => null,
    };
    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            if (form.asksCurrent)
              _field(
                name: 'corsair_password_current_field',
                label: 'Current password',
                controller: _current,
                isEnabled: !isBusy,
                error: currentError,
                autofillHint: AutofillHints.password,
                validator: (text) => (text ?? '').isEmpty
                    ? 'Enter your current password.'
                    : null,
                onSubmitted: _newFocus.requestFocus,
              ),
            _field(
              name: 'corsair_password_new_field',
              label: 'New password',
              helper: '$minPasswordLength–$maxPasswordLength characters',
              controller: _new,
              focusNode: _newFocus,
              isEnabled: !isBusy,
              error: newError,
              autofillHint: AutofillHints.newPassword,
              validator: (text) => validatePlayerPassword(
                text,
                isRegistration: true,
                email: form.email,
              ),
              onSubmitted: () => unawaited(_submit()),
            ),
            if (error != null && currentError == null && newError == null)
              AuthNote(
                key: const ValueKey('corsair_password_error'),
                text: form.explain(error),
                isError: true,
              ),
            Semantics(
              identifier: 'corsair_password_submit_button',
              child: RealmButton(
                key: const ValueKey('corsair_password_submit_button'),
                onPressed: isBusy ? null : () => unawaited(_submit()),
                child: isBusy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: RealmSpinner(semanticsLabel: 'Saving password'),
                      )
                    : Text(form.submitLabel),
              ),
            ),
            Semantics(
              identifier: 'corsair_password_cancel_button',
              child: RealmButton.quiet(
                key: const ValueKey('corsair_password_cancel_button'),
                onPressed: isBusy ? null : form.onCancel,
                child: Text(form.cancelLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field({
    required String name,
    required String label,
    required TextEditingController controller,
    required bool isEnabled,
    required String? error,
    required String autofillHint,
    required FormFieldValidator<String> validator,
    required VoidCallback onSubmitted,
    FocusNode? focusNode,
    String? helper,
  }) => Semantics(
    identifier: name,
    label: label,
    child: RealmTextField(
      key: ValueKey(name),
      controller: controller,
      focusNode: focusNode,
      enabled: isEnabled,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: !_isVisible,
      keyboardType: .visiblePassword,
      textInputAction: controller == _new ? .done : .next,
      autofillHints: [autofillHint],
      label: label,
      helper: helper,
      error: error,
      validator: validator,
      onChanged: (_) => context.read<PasswordFormCubit>().edit(),
      onSubmitted: (_) => onSubmitted(),
      suffix: controller == _new
          ? Semantics(
              identifier: 'corsair_password_visibility_button',
              child: RealmIconButton(
                key: const ValueKey('corsair_password_visibility_button'),
                tooltip: _isVisible ? 'Hide passwords' : 'Show passwords',
                icon: Icon(_isVisible ? RealmIcons.eyeSlash : RealmIcons.eye),
                onPressed: () => setState(() => _isVisible = !_isVisible),
              ),
            )
          : null,
    ),
  );
}

/// A message inside a card, which screen readers say when it appears.
class const AuthNote({
  required final String text,
  final bool isError = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isError ? colors.dangerSoft : colors.leafSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            text,
            style: context.texts.body.copyWith(
              color: isError ? colors.onDangerSoft : colors.onLeafSoft,
            ),
          ),
        ),
      ),
    );
  }
}
