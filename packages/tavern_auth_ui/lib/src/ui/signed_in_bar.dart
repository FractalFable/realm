import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/session_cubit.dart';
import 'auth_form.dart';
import 'auth_strings.dart';

/// Says who is signed in, and signs them out with one tap. It belongs on every
/// staff screen, because several people share one tablet.
class SignedInBar extends StatelessWidget implements PreferredSizeWidget {
  /// Creates a bar for the bottom of a [RealmTopBar].
  const SignedInBar({super.key});

  // Until the staff app has a bar of our own.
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
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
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
              child: RealmIconButton(
                key: const ValueKey('tavern_auth_change_password_button'),
                tooltip: strings.changeTitle,
                icon: const Icon(RealmIcons.password),
                onPressed: () => _changePassword(context, strings),
              ),
            ),
            Semantics(
              identifier: 'tavern_auth_sign_out_button',
              // The name needs the room on a small phone.
              child: constraints.maxWidth < 320
                  ? RealmIconButton(
                      key: const ValueKey('tavern_auth_sign_out_button'),
                      tooltip: strings.signOut,
                      icon: const Icon(RealmIcons.signOut),
                      onPressed: () => _signOut(context, strings),
                    )
                  : RealmButton.soft(
                      key: const ValueKey('tavern_auth_sign_out_button'),
                      icon: const Icon(RealmIcons.signOut),
                      child: Text(strings.signOut),
                      onPressed: () => _signOut(context, strings),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _signOut(
    BuildContext context,
    AuthStrings strings,
  ) async {
    final toasts = RealmToasts.of(context);
    final result = await context.read<SessionCubit>().signOut();
    if (result.isErr) {
      toasts.show(strings.signOutFailed);
    }
  }

  static Future<void> _changePassword(
    BuildContext context,
    AuthStrings strings,
  ) async {
    final toasts = RealmToasts.of(context);
    await showRealmDialog<void>(
      context: context,
      builder: (context) => RealmDialogFrame(
        maxWidth: 448,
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
                  toasts.show(strings.passwordChanged);
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}
