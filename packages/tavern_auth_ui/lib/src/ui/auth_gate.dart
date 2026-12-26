import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/session_cubit.dart';
import 'auth_form.dart';
import 'auth_strings.dart';

/// Shows [child] to people who are signed in, and a sign-in form to others.
///
/// Needs an `AuthRepository` and a [SessionCubit] above the app's navigator.
/// Every page that needs a sign-in belongs in [child], or behind a gate of its
/// own: a page that is pushed on top while nobody is signed in stays there.
///
/// While someone is signed in, it reports every touch and key to the cubit.
class AuthGate extends StatefulWidget {
  /// Creates a gate in front of [child].
  const AuthGate({required this.heading, required this.child, super.key});

  /// Whose app this is, above the sign-in form.
  final Widget heading;

  /// What staff see. It starts anew for the next person.
  final Widget child;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  void initState() {
    super.initState();
    // Dialogs and menus are not below this widget, but count as well.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  void _onPointer(PointerEvent event) => _recordActivity();

  bool _onKey(KeyEvent event) {
    _recordActivity();
    return false; // Others still get the key.
  }

  void _recordActivity() => context.read<SessionCubit>().recordActivity();

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<SessionCubit, SessionState>(
        // Not when the page loads: its address may be further into the app.
        listenWhen: (before, now) =>
            now is SignedOut ||
            (before is SignedIn && _person(before) != _person(now)),
        listener: (context, _) {
          // Nothing that the last person opened stays on top.
          Navigator.of(
            context,
            rootNavigator: true,
          ).popUntil((route) => route.isFirst);
          RealmToasts.of(context).clear();
        },
        builder: (context, state) => switch (state) {
          SignedIn(:final session) => KeyedSubtree(
            key: ValueKey(session.accountId),
            child: widget.child,
          ),
          SessionLoading() => RealmPage(
            child: Center(
              child: RealmSpinner(
                semanticsLabel: AuthStrings.of(context).loading,
              ),
            ),
          ),
          SessionFailure(:final error) => _page(_failure(context, error)),
          SignedOut(:final hasEnded) => _page(
            _signInForm(context, hasEnded: hasEnded),
          ),
        },
      );

  static String? _person(SessionState state) =>
      state is SignedIn ? state.session.accountId : null;

  Widget _page(Widget content) => RealmPage(
    child: AuthFormPage(
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 32,
        children: [widget.heading, content],
      ),
    ),
  );

  Widget _failure(BuildContext context, ApiError error) {
    final strings = AuthStrings.of(context);
    return Column(
      spacing: 16,
      children: [
        Text(strings.explain(error), textAlign: .center),
        Semantics(
          identifier: 'tavern_auth_retry_button',
          child: RealmButton(
            key: const ValueKey('tavern_auth_retry_button'),
            onPressed: context.read<SessionCubit>().load,
            child: Text(strings.retry),
          ),
        ),
      ],
    );
  }

  Widget _signInForm(BuildContext context, {required bool hasEnded}) {
    final strings = AuthStrings.of(context);
    return AuthForm(
      title: strings.signInTitle,
      intro: hasEnded ? strings.signedOut : null,
      fields: const [.email, .password],
      submitLabel: strings.signInButton,
      send: (repository, values) => repository.signIn(
        .new(email: values(.email), password: values(.password)),
      ),
      explain: (error) => switch (error.code) {
        .unauthorized => strings.wrongSignIn,
        .notFound => strings.noAccounts,
        _ => strings.explain(error),
      },
    );
  }
}
