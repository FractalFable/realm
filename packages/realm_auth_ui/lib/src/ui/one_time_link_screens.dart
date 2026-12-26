import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'auth_form.dart';
import 'auth_strings.dart';

/// Creates the first admin account. The server prints the link to this screen
/// when it starts without an admin.
class SetupScreen extends StatelessWidget {
  /// Creates a screen for the [token] from the link.
  const SetupScreen({required this.token, required this.onDone, super.key});

  /// Proves that the person can read the server's log. Works once.
  final String token;

  /// Opens the app, where the new admin is signed in.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final strings = AuthStrings.of(context);
    return RealmPage(
      child: RealmFormPage(
        child: AuthForm(
          title: strings.setupTitle,
          intro: strings.setupIntro,
          fields: const [.email, .newPassword],
          submitLabel: strings.continueButton,
          send: (repository, values) => repository.completeSetup(
            .new(
              token: token,
              email: values(.email),
              password: values(.newPassword),
            ),
          ),
          explain: (error) => error.code == .notFound
              ? strings.linkEnded
              : strings.explain(error),
          onDone: onDone,
        ),
      ),
    );
  }
}

/// Lets an invited person choose their password.
class InviteScreen extends StatelessWidget {
  /// Creates a screen for the [token] from the link.
  const InviteScreen({required this.token, required this.onDone, super.key});

  /// From the link that the admin passed on. Works once.
  final String token;

  /// Opens the app, where the person is signed in.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final strings = AuthStrings.of(context);
    return RealmPage(
      child: RealmFormPage(
        child: AuthForm(
          title: strings.inviteTitle,
          intro: strings.inviteIntro,
          fields: const [.newPassword],
          submitLabel: strings.continueButton,
          send: (repository, values) => repository.acceptInvite(
            .new(token: token, password: values(.newPassword)),
          ),
          explain: (error) => error.code == .notFound
              ? strings.linkEnded
              : strings.explain(error),
          onDone: onDone,
        ),
      ),
    );
  }
}
