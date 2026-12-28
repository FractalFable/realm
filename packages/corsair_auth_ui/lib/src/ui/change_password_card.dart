import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/player_auth_cubit.dart';
import 'password_form.dart';

/// Lets the player with this [email] change their password. The form is closed
/// until they ask for it.
class const ChangePasswordCard({
  required final String email,
  required final double padding,
  super.key,
}) extends StatefulWidget {
  @override
  State<ChangePasswordCard> createState() => _ChangePasswordCardState();
}

class _ChangePasswordCardState extends State<ChangePasswordCard> {
  bool _isOpen = false;
  bool _hasChanged = false;

  void _show({required bool isOpen, bool hasChanged = false}) {
    if (mounted) {
      setState(() {
        _isOpen = isOpen;
        _hasChanged = hasChanged;
      });
    }
  }

  static String _explain(ApiError error) => switch (error.code) {
    // The request may have arrived all the same.
    .networkError || .serviceUnavailable || .internalError =>
      'The server did not confirm the change. Try again in a moment. If your '
          'current password no longer works then, the new one already does.',
    _ => error.message,
  };

  @override
  Widget build(BuildContext context) => RealmCard(
    child: Padding(
      padding: .all(widget.padding),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          Semantics(
            header: true,
            child: Text('Password', style: context.texts.heading),
          ),
          if (_hasChanged)
            const AuthNote(
              key: ValueKey('corsair_password_changed'),
              text: 'Password changed. Your other devices are signed out.',
            ),
          if (_isOpen)
            PasswordForm(
              asksCurrent: true,
              email: widget.email,
              submitLabel: 'Save Password',
              send: (current, next) => context
                  .read<PlayerAuthCubit>()
                  .changePassword(currentPassword: current, newPassword: next),
              explain: _explain,
              onDone: () => _show(isOpen: false, hasChanged: true),
              cancelLabel: 'Cancel',
              onCancel: () => _show(isOpen: false),
            )
          else
            Semantics(
              identifier: 'corsair_profile_change_password_button',
              child: RealmButton.outline(
                key: const ValueKey('corsair_profile_change_password_button'),
                onPressed: () => _show(isOpen: true),
                icon: const Icon(RealmIcons.lock),
                child: const Text('Change Password'),
              ),
            ),
        ],
      ),
    ),
  );
}
