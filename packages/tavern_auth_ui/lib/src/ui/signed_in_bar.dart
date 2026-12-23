import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/session_cubit.dart';
import 'auth_form.dart';
import 'auth_strings.dart';

/// Says who is signed in, and signs them out with one tap. It belongs on every
/// staff screen, because several people share one tablet.
class SignedInBar extends StatelessWidget implements PreferredSizeWidget {
  /// Creates a bar for the bottom of an [AppBar].
  const SignedInBar({super.key});

  @override
  Size get preferredSize => const .fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final strings = AuthStrings.of(context);
    final state = context.watch<SessionCubit>().state;
    if (state is! SignedIn) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              state.label,
              key: const ValueKey('tavern_auth_signed_in_name'),
              overflow: .ellipsis,
            ),
          ),
          Semantics(
            identifier: 'tavern_auth_change_password_button',
            child: IconButton(
              key: const ValueKey('tavern_auth_change_password_button'),
              tooltip: strings.changeTitle,
              icon: const Icon(Icons.password),
              onPressed: () => _changePassword(context, strings),
            ),
          ),
          Semantics(
            identifier: 'tavern_auth_sign_out_button',
            child: FilledButton.tonalIcon(
              key: const ValueKey('tavern_auth_sign_out_button'),
              icon: const Icon(Icons.logout),
              label: Text(strings.signOut),
              onPressed: () => _signOut(context, strings),
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _signOut(
    BuildContext context,
    AuthStrings strings,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await context.read<SessionCubit>().signOut();
    if (result.isErr) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(strings.signOutFailed)));
    }
  }

  static Future<void> _changePassword(
    BuildContext context,
    AuthStrings strings,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        key: const ValueKey('tavern_auth_change_password_dialog'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AuthForm(
              title: strings.changeTitle,
              fields: const [.password, .newPassword],
              submitLabel: strings.save,
              send: (repository, values) => repository.changePassword(
                .new(
                  currentPassword: values(.password),
                  newPassword: values(.newPassword),
                ),
              ),
              explain: strings.explain,
              onCancel: () => Navigator.pop(context),
              onDone: () {
                // The gate has closed it already if the session ended.
                if (ModalRoute.of(context)?.isCurrent ?? false) {
                  Navigator.pop(context);
                  messenger
                    ..clearSnackBars()
                    ..showSnackBar(
                      SnackBar(content: Text(strings.passwordChanged)),
                    );
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}
