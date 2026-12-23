import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../cubit/auth_form_cubit.dart';
import '../cubit/session_cubit.dart';
import '../repositories/auth_repository.dart';
import 'auth_strings.dart';

/// What an [AuthForm] can ask for.
enum AuthField {
  /// The address that names the account.
  email,

  /// The password that the account has.
  password,

  /// The one it is going to have.
  newPassword,
}

/// Asks for some [fields], sends them, and signs in with the answer.
///
/// Needs an [AuthRepository] and a [SessionCubit] above it. The passwords stay
/// in the text fields, and are gone with this widget.
class AuthForm extends StatelessWidget {
  /// Creates a form whose button says [submitLabel].
  const AuthForm({
    required this.title,
    required this.fields,
    required this.submitLabel,
    required this.send,
    required this.explain,
    super.key,
    this.intro,
    this.onDone,
    this.onCancel,
  });

  /// What the form is for.
  final String title;

  /// More about it.
  final String? intro;

  /// What to ask for, from top to bottom.
  final List<AuthField> fields;

  /// Label of the button that sends the form.
  final String submitLabel;

  /// Sends what the person entered.
  final Future<ApiResult<SessionDto>> Function(
    AuthRepository repository,
    String Function(AuthField field) values,
  )
  send;

  /// What to say about an error that belongs to no field.
  final String Function(ApiError error) explain;

  /// Called after the session has changed.
  final VoidCallback? onDone;

  /// Closes the form. Without it, there is no such button.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => AuthFormCubit(),
    child: BlocListener<AuthFormCubit, AuthFormState>(
      listener: (context, state) {
        if (state is AuthFormDone) {
          // Usable again, in case the session has ended already.
          context.read<AuthFormCubit>().edit();
          onDone?.call();
        }
      },
      child: _Fields(form: this),
    ),
  );
}

class _Fields extends StatefulWidget {
  const _Fields({required this.form});

  final AuthForm form;

  @override
  State<_Fields> createState() => _FieldsState();
}

class _FieldsState extends State<_Fields> {
  final _formKey = GlobalKey<FormState>();
  late final Map<AuthField, TextEditingController> _inputs = {
    for (final field in widget.form.fields) field: TextEditingController(),
  };
  late final Map<AuthField, FocusNode> _focus = {
    for (final field in widget.form.fields) field: FocusNode(),
  };
  bool _isPasswordVisible = false;

  @override
  void dispose() {
    for (final node in _focus.values) {
      node.dispose();
    }
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      final values = {
        for (final MapEntry(:key, :value) in _inputs.entries) key: value.text,
      };
      final repository = context.read<AuthRepository>();
      final sessions = context.read<SessionCubit>();
      final send = widget.form.send;
      unawaited(
        context.read<AuthFormCubit>().submit(() async {
          final result = await send(repository, (field) => values[field]!);
          // The server has acted, also if this form is gone by now.
          await _follow(sessions, result);
          return result;
        }),
      );
    }
  }

  static Future<void> _follow(
    SessionCubit sessions,
    ApiResult<SessionDto> result,
  ) async {
    switch (result) {
      case Ok(:final value):
        await sessions.enter(value);
      case Err(:final error) when error.code == .unauthorized:
        // Too many wrong passwords end the session.
        await sessions.refresh();
      case Err():
        break;
    }
  }

  void _next(AuthField field) {
    final fields = widget.form.fields;
    if (field == fields.last) {
      _submit();
    } else {
      // Not the button that shows the password, which comes next otherwise.
      _focus[fields[fields.indexOf(field) + 1]]!.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;
    final strings = AuthStrings.of(context);
    final theme = Theme.of(context);
    final state = context.watch<AuthFormCubit>().state;
    final isBusy = state is AuthFormSending || state is AuthFormDone;
    final error = state is AuthFormRefused ? state.error : null;
    final fieldErrors = {
      for (final field in form.fields)
        field: ?_serverError(field, error, strings),
    };
    return PopScope(
      canPop: !isBusy, // The server may be acting on it already.
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              Semantics(
                header: true,
                child: Text(form.title, style: theme.textTheme.headlineSmall),
              ),
              if (form.intro case final intro?) Text(intro),
              for (final field in form.fields)
                _field(field, strings, fieldErrors[field], isEnabled: !isBusy),
              if (error != null && fieldErrors.isEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    form.explain(error),
                    key: const ValueKey('tavern_auth_error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Semantics(
                identifier: 'tavern_auth_submit_button',
                child: FilledButton(
                  key: const ValueKey('tavern_auth_submit_button'),
                  style: FilledButton.styleFrom(minimumSize: const .new(0, 48)),
                  onPressed: isBusy ? null : _submit,
                  child: isBusy
                      ? SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: strings.loading,
                          ),
                        )
                      : Text(form.submitLabel),
                ),
              ),
              if (form.onCancel case final onCancel?)
                Semantics(
                  identifier: 'tavern_auth_cancel_button',
                  child: TextButton(
                    key: const ValueKey('tavern_auth_cancel_button'),
                    onPressed: isBusy ? null : onCancel,
                    child: Text(strings.cancel),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    AuthField field,
    AuthStrings strings,
    String? serverError, {
    required bool isEnabled,
  }) {
    final name = 'tavern_auth_${field.name}_field';
    final isEmail = field == .email;
    final toggleLabel = _isPasswordVisible
        ? strings.hidePassword
        : strings.showPassword;
    return Semantics(
      identifier: name,
      child: TextFormField(
        key: ValueKey(name),
        controller: _inputs[field],
        focusNode: _focus[field],
        enabled: isEnabled,
        autofocus: field == widget.form.fields.first,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: !isEmail && !_isPasswordVisible,
        keyboardType: isEmail ? .emailAddress : .visiblePassword,
        textInputAction: field == widget.form.fields.last ? .done : .next,
        autofillHints: [
          switch (field) {
            .email => AutofillHints.username,
            .password => AutofillHints.password,
            .newPassword => AutofillHints.newPassword,
          },
        ],
        validator: (text) => _problem(field, text ?? '', strings),
        onChanged: (_) => context.read<AuthFormCubit>().edit(),
        onFieldSubmitted: (_) => _next(field),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          errorMaxLines: 3,
          errorText: serverError,
          labelText: switch (field) {
            .email => strings.email,
            .password when _inputs.containsKey(AuthField.newPassword) =>
              strings.currentPassword,
            .password => strings.password,
            .newPassword => strings.newPassword,
          },
          helperText: field == .newPassword ? strings.newPasswordHint : null,
          suffixIcon: isEmail
              ? null
              : Semantics(
                  identifier: '${name}_toggle',
                  child: IconButton(
                    key: ValueKey('${name}_toggle'),
                    tooltip: toggleLabel,
                    icon: Icon(
                      _isPasswordVisible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () => setState(
                      () => _isPasswordVisible = !_isPasswordVisible,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  String? _problem(AuthField field, String text, AuthStrings strings) =>
      switch (field) {
        .email => normalizeEmail(text) == null ? strings.invalidEmail : null,
        .password => text.isEmpty ? strings.missingPassword : null,
        .newPassword => switch (checkNewPassword(
          text,
          email: _inputs[AuthField.email]?.text,
        )) {
          null => null,
          final problem => strings.passwordProblem(problem),
        },
      };

  /// What the server said about [field]. It calls the only password of a form
  /// `password`, also if that is a new one.
  String? _serverError(AuthField field, ApiError? error, AuthStrings strings) {
    final fields = error?.fieldErrors ?? const {};
    final reason = switch (field) {
      .email => fields['email'],
      .password => fields['currentPassword'] ?? fields['password'],
      .newPassword => fields['newPassword'] ?? fields['password'],
    };
    return switch (reason) {
      null => null,
      _ when field == .email => strings.invalidEmail,
      'wrong' => strings.wrongPassword,
      final name => switch (PasswordProblem.values.asNameMap()[name]) {
        null => strings.failed,
        final problem => strings.passwordProblem(problem),
      },
    };
  }
}

/// Puts a form in the middle of the screen, also on a phone with its keyboard
/// open.
class AuthFormPage extends StatelessWidget {
  /// Creates a page around [child].
  const AuthFormPage({required this.child, super.key});

  /// The form.
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: child,
        ),
      ),
    ),
  );
}
