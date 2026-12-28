import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/player_auth_cubit.dart';
import '../cubit/player_auth_state.dart';
import 'password_form.dart';

/// Lets a player who forgot their password choose a new one, with the link from
/// `corsair_server reset-password`.
///
/// Expects a [PlayerAuthCubit] above it in the widget tree.
class const CorsairResetPasswordScreen({
  /// From the link. Works once.
  required final String token,

  /// Leaves this page: for the profile once the player is signed in, or else
  /// for signing in.
  required final VoidCallback onDone,

  /// Asks, if there is a reason to, before the player signs out. Without it, or
  /// when it returns `true`, they do.
  final Future<bool> Function()? confirmSignOut,
  super.key,
}) extends StatefulWidget {
  @override
  State<CorsairResetPasswordScreen> createState() =>
      _CorsairResetPasswordScreenState();
}

class _CorsairResetPasswordScreenState
    extends State<CorsairResetPasswordScreen> {
  /// Whether the form was sent. Signing in is then part of its answer, so the
  /// form stays until [CorsairResetPasswordScreen.onDone].
  bool _isSending = false;

  Future<ApiResult<void>> _send(String password) async {
    setState(() => _isSending = true);
    final result = await context.read<PlayerAuthCubit>().resetPassword(
      token: widget.token,
      newPassword: password,
    );
    if (mounted && !result.isOk) {
      setState(() => _isSending = false);
    }
    return result;
  }

  Future<void> _signOut() async {
    final cubit = context.read<PlayerAuthCubit>();
    if (await widget.confirmSignOut?.call() ?? true) {
      await cubit.signOut();
    }
  }

  static String _explain(ApiError error) => switch (error.code) {
    .notFound =>
      'This link no longer works. If you have already chosen a new password '
          'with it, sign in with that. Otherwise ask for a new link.',
    // The request may have arrived all the same.
    .networkError || .serviceUnavailable || .internalError =>
      'The server did not confirm your new password. Try again in a moment.',
    _ => error.message,
  };

  @override
  Widget build(BuildContext context) => RealmPage(
    child: ForestScene(
      child: SafeArea(
        child: BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
          builder: (context, state) => switch (state) {
            PlayerAuthLoading() => const Center(
              child: RealmSpinner(
                key: ValueKey('corsair_reset_loading'),
                semanticsLabel: 'Checking player session',
              ),
            ),
            PlayerAuthSignedIn() when !_isSending => _card(
              context,
              title: 'You are signed in',
              text:
                  'This browser is signed in as ${state.profile.handle}. To '
                  'use this link for another account, sign out first. If the '
                  'page for a new password does not come up then, open the '
                  'link again.',
              children: [
                if (state.errorMessage case final error?)
                  AuthNote(text: error, isError: true),
                Semantics(
                  identifier: 'corsair_reset_sign_out_button',
                  child: RealmButton(
                    key: const ValueKey('corsair_reset_sign_out_button'),
                    onPressed: () => unawaited(_signOut()),
                    child: const Text('Sign Out'),
                  ),
                ),
                Semantics(
                  identifier: 'corsair_reset_stay_button',
                  child: RealmButton.quiet(
                    key: const ValueKey('corsair_reset_stay_button'),
                    onPressed: widget.onDone,
                    child: Text('Stay ${state.profile.handle}'),
                  ),
                ),
              ],
            ),
            PlayerAuthSignedIn() || PlayerAuthSignedOut() => _card(
              context,
              title: 'Choose a new password',
              text: 'After that, you are signed in.',
              children: [
                PasswordForm(
                  submitLabel: 'Save and Sign In',
                  send: (_, password) => _send(password),
                  explain: _explain,
                  onDone: widget.onDone,
                  cancelLabel: 'Go to Sign In',
                  onCancel: widget.onDone,
                ),
              ],
            ),
          },
        ),
      ),
    ),
  );

  Widget _card(
    BuildContext context, {
    required String title,
    required String text,
    required List<Widget> children,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final isExpanded = constraints.maxWidth >= 600;
      return Center(
        child: SingleChildScrollView(
          padding: .all(isExpanded ? 32 : 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: RealmCard(
              child: Padding(
                padding: .all(isExpanded ? 28 : 20),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: context.texts.heading),
                    ),
                    Text(text, style: context.texts.body),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
