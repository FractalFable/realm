import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/session_cubit.dart';
import 'auth_form.dart';
import 'auth_strings.dart';

/// Shows [child] to admins who have confirmed their password a short while ago,
/// and asks other admins for it.
///
/// The server checks this too. If it refuses something in [child], call
/// [SessionCubit.refresh], and this asks for the password again.
class ConfirmedAdminGate extends StatelessWidget {
  /// Creates a gate in front of [child].
  const ConfirmedAdminGate({required this.child, super.key});

  /// What admins see.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    return BlocConsumer<SessionCubit, SessionState>(
      listenWhen: (before, now) =>
          _isConfirmed(before) && now is SignedIn && !_isConfirmed(now),
      listener: (context, _) {
        // Shows the question, not a dialog that [child] has opened. If this page
        // itself is closing, there is nothing left to close.
        if (route != null && route.isActive) {
          Navigator.of(context).popUntil((other) => other == route);
        }
      },
      builder: _build,
    );
  }

  static bool _isConfirmed(SessionState state) =>
      state is SignedIn && state.session.isElevated;

  Widget _build(BuildContext context, SessionState state) {
    final strings = AuthStrings.of(context);
    return switch (state) {
      SignedIn(:final session) when session.role != .admin => Center(
        child: Text(strings.onlyAdmins),
      ),
      SignedIn(:final session) when session.isElevated => child,
      SignedIn() => RealmFormPage(
        child: AuthForm(
          title: strings.confirmTitle,
          intro: strings.confirmIntro,
          fields: const [.password],
          submitLabel: strings.continueButton,
          send: (repository, values) =>
              repository.confirmPassword(.new(password: values(.password))),
          explain: strings.explain,
        ),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}
