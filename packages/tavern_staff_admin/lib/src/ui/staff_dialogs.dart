import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/add_staff_cubit.dart';
import 'staff_strings.dart';

/// Asks whether to go on with [title], after saying what it does, and then
/// waits for [send]. Returns `null` if the admin changed their mind.
///
/// The dialog stays until the answer is there, because that can be an invite
/// link, which the server shows only once.
Future<ApiResult<T>?> confirmStaffChange<T>(
  BuildContext context, {
  required String title,
  required String text,
  required Future<ApiResult<T>> Function() send,
}) => showDialog(
  context: context,
  builder: (_) => _ConfirmDialog<T>(title: title, text: text, send: send),
);

class _ConfirmDialog<T> extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.text,
    required this.send,
  });

  final String title;
  final String text;
  final Future<ApiResult<T>> Function() send;

  @override
  State<_ConfirmDialog<T>> createState() => _ConfirmDialogState<T>();
}

class _ConfirmDialogState<T> extends State<_ConfirmDialog<T>> {
  bool _isBusy = false;

  Future<void> _send() async {
    if (_isBusy) {
      return; // A second tap before the button was drawn as disabled.
    }
    setState(() => _isBusy = true);
    final result = await widget.send();
    if (mounted) {
      _close(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_staff_admin_confirm_dialog'),
        scrollable: true,
        title: Text(widget.title),
        content: Text(widget.text),
        actions: [
          _CancelButton(
            onPressed: _isBusy ? null : () => Navigator.pop(context),
          ),
          Semantics(
            identifier: 'tavern_staff_admin_confirm_button',
            child: FilledButton(
              key: const ValueKey('tavern_staff_admin_confirm_button'),
              onPressed: _isBusy ? null : _send,
              child: Text(_isBusy ? strings.loading : strings.next),
            ),
          ),
        ],
      ),
    );
  }
}

/// Closes the dialog at [context] with [result], unless something else has
/// closed it already, such as the end of the session.
void _close<T>(BuildContext context, T result) {
  if (ModalRoute.of(context)?.isCurrent ?? false) {
    Navigator.pop(context, result);
  }
}

/// Asks for a new name. Returns `null` if the admin changed their mind.
Future<String?> askStaffName(BuildContext context, {String? current}) =>
    showDialog(
      context: context,
      builder: (_) => _RenameDialog(current: current),
    );

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current});

  final String? current;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.pop(context, _name.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(strings.rename),
      content: Form(
        key: _formKey,
        child: _NameField(controller: _name, onSubmitted: _submit),
      ),
      actions: [
        _CancelButton(onPressed: () => Navigator.pop(context)),
        Semantics(
          identifier: 'tavern_staff_admin_save_button',
          child: FilledButton(
            key: const ValueKey('tavern_staff_admin_save_button'),
            onPressed: _submit,
            child: Text(strings.save),
          ),
        ),
      ],
    );
  }
}

/// Someone who was added, and the secret for their invite link.
typedef AddedStaff = ({String name, StaffInviteDto invite});

/// Asks who to add, and adds them with [send]. Returns `null` if the admin
/// changed their mind.
Future<AddedStaff?> askNewStaff(
  BuildContext context,
  Future<ApiResult<StaffInviteDto>> Function(AddStaffRequest request) send,
) => showDialog(
  context: context,
  builder: (_) => BlocProvider(
    create: (_) => AddStaffCubit(send),
    child: const _AddDialog(),
  ),
);

class _AddDialog extends StatefulWidget {
  const _AddDialog();

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  bool _isAdmin = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      unawaited(
        context.read<AddStaffCubit>().submit(
          .new(
            displayName: _name.text,
            email: _email.text,
            role: _isAdmin ? .admin : .member,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    return BlocConsumer<AddStaffCubit, AddStaffState>(
      listener: (context, state) {
        if (state is AddStaffDone) {
          _close<AddedStaff>(context, (
            name: _name.text.trim(),
            invite: state.invite,
          ));
        }
      },
      builder: (context, state) {
        final isBusy = state is AddStaffSending || state is AddStaffDone;
        final error = state is AddStaffRefused ? state.error : null;
        final emailError = switch (error?.fieldErrors['email']) {
          null => null,
          'taken' => strings.emailTaken,
          _ => strings.invalidEmail,
        };
        return PopScope(
          canPop: !isBusy, // Closing would lose the link.
          child: AlertDialog(
            key: const ValueKey('tavern_staff_admin_add_dialog'),
            scrollable: true,
            title: Text(strings.add),
            content: Form(
              key: _formKey,
              onChanged: context.read<AddStaffCubit>().edit,
              child: Column(
                mainAxisSize: .min,
                spacing: 16,
                children: [
                  _NameField(controller: _name, isEnabled: !isBusy),
                  Semantics(
                    identifier: 'tavern_staff_admin_email_field',
                    child: TextFormField(
                      key: const ValueKey('tavern_staff_admin_email_field'),
                      controller: _email,
                      enabled: !isBusy,
                      autocorrect: false,
                      keyboardType: .emailAddress,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        labelText: strings.email,
                        errorText: emailError,
                        errorMaxLines: 3,
                      ),
                      validator: (text) => normalizeEmail(text ?? '') == null
                          ? strings.invalidEmail
                          : null,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                  ),
                  Semantics(
                    identifier: 'tavern_staff_admin_role_switch',
                    child: SwitchListTile(
                      key: const ValueKey('tavern_staff_admin_role_switch'),
                      contentPadding: .zero,
                      title: Text(strings.admin),
                      subtitle: Text(strings.adminHint),
                      value: _isAdmin,
                      onChanged: isBusy
                          ? null
                          : (value) => setState(() => _isAdmin = value),
                    ),
                  ),
                  if (error != null && emailError == null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.explain(error),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              _CancelButton(
                onPressed: isBusy ? null : () => Navigator.pop(context),
              ),
              Semantics(
                identifier: 'tavern_staff_admin_save_button',
                child: FilledButton(
                  key: const ValueKey('tavern_staff_admin_save_button'),
                  onPressed: isBusy ? null : _submit,
                  child: Text(isBusy ? strings.loading : strings.next),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    this.isEnabled = true,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool isEnabled;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    final onSubmitted = this.onSubmitted;
    return Semantics(
      identifier: 'tavern_staff_admin_name_field',
      child: TextFormField(
        key: const ValueKey('tavern_staff_admin_name_field'),
        controller: controller,
        enabled: isEnabled,
        autofocus: true,
        textCapitalization: .words,
        textInputAction: onSubmitted == null ? .next : .done,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: strings.name,
          errorMaxLines: 3,
        ),
        validator: (text) => normalizeDisplayName(text ?? '') == null
            ? strings.invalidName
            : null,
        onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
      ),
    );
  }
}

class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_staff_admin_cancel_button',
    child: TextButton(
      key: const ValueKey('tavern_staff_admin_cancel_button'),
      onPressed: onPressed,
      child: Text(StaffStrings.of(context).cancel),
    ),
  );
}
