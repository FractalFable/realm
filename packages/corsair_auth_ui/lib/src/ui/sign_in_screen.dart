import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/player_auth_cubit.dart';
import '../cubit/player_auth_state.dart';
import 'auth_validation.dart';
import 'password_form.dart' show AuthNote;

/// Responsive sign-in and optional self-registration screen for Corsair.
///
/// Expects a [PlayerAuthCubit] above it in the widget tree. Players can toggle
/// between Sign In and Create Account. While the server's
/// [CorsairConfigDto.registrationMode] is [RegistrationMode.inviteOnly], a
/// notice says so, and creating an account also asks for an invite code.
class CorsairSignInScreen extends StatefulWidget {
  /// Creates a Corsair sign-in screen.
  ///
  /// Pass [onContinueSolo] to show an optional "Play Solo Offline" button, and
  /// [inviteCode] to start with creating an account.
  const CorsairSignInScreen({
    super.key,
    this.onContinueSolo,
    this.title = 'Corsair',
    this.inviteCode,
  });

  /// Invoked when the player chooses to continue in solo offline mode.
  final VoidCallback? onContinueSolo;

  /// Heading displayed at the top of the card.
  final String title;

  /// The code from the invite link that the player opened, if any.
  final String? inviteCode;

  @override
  State<CorsairSignInScreen> createState() => _CorsairSignInScreenState();
}

class _CorsairSignInScreenState extends State<CorsairSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _handleController = TextEditingController();
  final _passwordController = TextEditingController();
  late final _inviteController = TextEditingController(text: widget.inviteCode);
  final _emailFocus = FocusNode();
  final _handleFocus = FocusNode();
  final _inviteFocus = FocusNode();
  final _passwordFocus = FocusNode();

  late bool _createAccountMode = widget.inviteCode != null;
  bool _passwordVisible = false;

  /// Whether the player asked what to do about a forgotten password.
  bool _hasForgotten = false;

  @override
  void dispose() {
    _emailController.dispose();
    _handleController.dispose();
    _passwordController.dispose();
    _inviteController.dispose();
    _emailFocus.dispose();
    _handleFocus.dispose();
    _inviteFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _setMode({required bool createAccount}) {
    if (_createAccountMode == createAccount) {
      return;
    }
    setState(() {
      _createAccountMode = createAccount;
      _hasForgotten = false;
    });
    _formKey.currentState?.reset();
    context.read<PlayerAuthCubit>().clearMessages();
  }

  void _submit(PlayerAuthSignedOut state) {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final cubit = context.read<PlayerAuthCubit>();
    if (_createAccountMode) {
      unawaited(
        cubit.register(
          email: _emailController.text,
          password: _passwordController.text,
          handle: _handleController.text,
          inviteCode: _inviteController.text,
        ),
      );
    } else {
      unawaited(
        cubit.signIn(
          email: _emailController.text,
          password: _passwordController.text,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => RealmPage(
    child: ForestScene(
      child: SafeArea(
        child: BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
          builder: (context, state) => switch (state) {
            PlayerAuthLoading() => const Center(
              child: RealmSpinner(
                key: ValueKey('corsair_auth_loading'),
                semanticsLabel: 'Loading player authentication',
              ),
            ),
            PlayerAuthSignedIn(:final profile) => _buildCenteredCard(
              context,
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                spacing: 12,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Signed in as ${profile.handle}',
                      style: context.texts.heading,
                    ),
                  ),
                  Text(
                    'Your player session is active.',
                    style: context.texts.body,
                  ),
                ],
              ),
            ),
            final PlayerAuthSignedOut signedOut => _buildCenteredCard(
              context,
              child: _buildForm(context, signedOut),
            ),
          },
        ),
      ),
    ),
  );

  Widget _buildCenteredCard(BuildContext context, {required Widget child}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final isExpanded = constraints.maxWidth >= 600;
          final outerPadding = isExpanded ? 32.0 : 16.0;
          final innerPadding = isExpanded ? 28.0 : 20.0;
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(outerPadding),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: RealmCard(
                  child: Padding(
                    padding: EdgeInsets.all(innerPadding),
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      );

  Widget _buildForm(BuildContext context, PlayerAuthSignedOut state) {
    final colors = context.colors;
    final needsInvite = state.config.registrationMode == .inviteOnly;
    final isRegistering = _createAccountMode;
    final isBusy = state.busy;

    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            Semantics(
              header: true,
              child: Text(
                widget.title,
                style: context.texts.title,
                textAlign: .center,
              ),
            ),
            Text(
              isRegistering
                  ? 'Create a player account to save decks and play online.'
                  : 'Sign in with your player account.',
              style: context.texts.body,
              textAlign: .center,
            ),
            _ModeToggle(
              isRegistering: isRegistering,
              enabled: !isBusy,
              onSelectSignIn: () => _setMode(createAccount: false),
              onSelectRegister: () => _setMode(createAccount: true),
            ),
            if (needsInvite)
              DecoratedBox(
                key: const ValueKey('corsair_auth_invite_only_note'),
                decoration: BoxDecoration(
                  color: colors.sunken,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: .start,
                    spacing: 10,
                    children: [
                      Icon(RealmIcons.lock, color: colors.ink, size: 20),
                      Expanded(
                        child: Text(
                          'New accounts need an invite from whoever runs '
                          'this server. Each invite works once.',
                          style: context.texts.small.copyWith(
                            color: colors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (isRegistering && needsInvite)
              Semantics(
                identifier: 'corsair_auth_invite_field',
                label: 'Invite code',
                child: RealmTextField(
                  key: const ValueKey('corsair_auth_invite_field'),
                  controller: _inviteController,
                  focusNode: _inviteFocus,
                  enabled: !isBusy,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: .next,
                  validator: validateInviteCode,
                  onChanged: (_) =>
                      context.read<PlayerAuthCubit>().clearMessages(),
                  onSubmitted: (_) => _emailFocus.requestFocus(),
                  label: 'Invite code',
                  helper: 'Your invite link, or its last part',
                ),
              ),
            Semantics(
              identifier: 'corsair_auth_email_field',
              label: 'Email address',
              child: RealmTextField(
                key: const ValueKey('corsair_auth_email_field'),
                controller: _emailController,
                focusNode: _emailFocus,
                enabled: !isBusy,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: .emailAddress,
                textInputAction: .next,
                autofillHints: const [AutofillHints.email],
                validator: validatePlayerEmail,
                onChanged: (_) =>
                    context.read<PlayerAuthCubit>().clearMessages(),
                onSubmitted: (_) {
                  if (isRegistering) {
                    _handleFocus.requestFocus();
                  } else {
                    _passwordFocus.requestFocus();
                  }
                },
                label: 'Email',
              ),
            ),
            if (isRegistering)
              Semantics(
                identifier: 'corsair_auth_handle_field',
                label: 'Player handle',
                child: RealmTextField(
                  key: const ValueKey('corsair_auth_handle_field'),
                  controller: _handleController,
                  focusNode: _handleFocus,
                  enabled: !isBusy,
                  autocorrect: false,
                  textInputAction: .next,
                  autofillHints: const [AutofillHints.nickname],
                  validator: validatePlayerHandle,
                  onChanged: (_) =>
                      context.read<PlayerAuthCubit>().clearMessages(),
                  onSubmitted: (_) => _passwordFocus.requestFocus(),
                  label: 'Player handle',
                  helper: '$minHandleLength–$maxHandleLength characters',
                ),
              ),
            Semantics(
              identifier: 'corsair_auth_password_field',
              label: 'Password',
              child: RealmTextField(
                key: const ValueKey('corsair_auth_password_field'),
                controller: _passwordController,
                focusNode: _passwordFocus,
                enabled: !isBusy,
                autocorrect: false,
                enableSuggestions: false,
                obscureText: !_passwordVisible,
                keyboardType: .visiblePassword,
                textInputAction: .done,
                autofillHints: [
                  if (isRegistering)
                    AutofillHints.newPassword
                  else
                    AutofillHints.password,
                ],
                validator: (value) => validatePlayerPassword(
                  value,
                  isRegistration: isRegistering,
                  email: _emailController.text,
                ),
                onChanged: (_) =>
                    context.read<PlayerAuthCubit>().clearMessages(),
                onSubmitted: (_) => _submit(state),
                label: 'Password',
                helper: '$minPasswordLength–$maxPasswordLength characters',
                suffix: Semantics(
                  identifier: 'corsair_auth_password_visibility_button',
                  child: RealmIconButton(
                    key: const ValueKey(
                      'corsair_auth_password_visibility_button',
                    ),
                    tooltip: _passwordVisible
                        ? 'Hide password'
                        : 'Show password',
                    icon: Icon(
                      _passwordVisible ? RealmIcons.eyeSlash : RealmIcons.eye,
                    ),
                    onPressed: () =>
                        setState(() => _passwordVisible = !_passwordVisible),
                  ),
                ),
              ),
            ),
            if (state.errorMessage case final message?)
              Semantics(
                liveRegion: true,
                child: DecoratedBox(
                  key: const ValueKey('corsair_auth_error_banner'),
                  decoration: BoxDecoration(
                    color: colors.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      message,
                      style: context.texts.body.copyWith(
                        color: colors.onDangerSoft,
                      ),
                    ),
                  ),
                ),
              ),
            Semantics(
              identifier: 'corsair_auth_submit_button',
              child: RealmButton(
                key: const ValueKey('corsair_auth_submit_button'),
                onPressed: isBusy ? null : () => _submit(state),
                child: isBusy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: RealmSpinner(
                          semanticsLabel: 'Submitting authentication request',
                        ),
                      )
                    : Text(isRegistering ? 'Create Account' : 'Sign In'),
              ),
            ),
            if (!isRegistering)
              if (_hasForgotten)
                const AuthNote(
                  key: ValueKey('corsair_auth_forgot_note'),
                  text:
                      'Ask whoever runs this server for a link to choose a new '
                      'password. Your decks and results stay.',
                )
              else
                Semantics(
                  identifier: 'corsair_auth_forgot_button',
                  child: RealmButton.quiet(
                    key: const ValueKey('corsair_auth_forgot_button'),
                    onPressed: () => setState(() => _hasForgotten = true),
                    child: const Text('Forgot your password?'),
                  ),
                ),
            if (widget.onContinueSolo case final onContinueSolo?) ...[
              const RealmDivider(),
              Semantics(
                identifier: 'corsair_auth_solo_button',
                child: RealmButton.outline(
                  key: const ValueKey('corsair_auth_solo_button'),
                  onPressed: isBusy ? null : onContinueSolo,
                  icon: const Icon(RealmIcons.lightning),
                  child: const Text('Play Solo Offline'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.isRegistering,
    required this.enabled,
    required this.onSelectSignIn,
    required this.onSelectRegister,
  });

  final bool isRegistering;
  final bool enabled;
  final VoidCallback onSelectSignIn;
  final VoidCallback onSelectRegister;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: Semantics(
          selected: !isRegistering,
          identifier: 'corsair_auth_mode_sign_in',
          child: !isRegistering
              ? RealmButton.soft(
                  key: const ValueKey('corsair_auth_mode_sign_in'),
                  onPressed: enabled ? onSelectSignIn : null,
                  child: const Text('Sign In'),
                )
              : RealmButton.outline(
                  key: const ValueKey('corsair_auth_mode_sign_in'),
                  onPressed: enabled ? onSelectSignIn : null,
                  child: const Text('Sign In'),
                ),
        ),
      ),
      Expanded(
        child: Semantics(
          selected: isRegistering,
          identifier: 'corsair_auth_mode_register',
          child: isRegistering
              ? RealmButton.soft(
                  key: const ValueKey('corsair_auth_mode_register'),
                  onPressed: enabled ? onSelectRegister : null,
                  child: const Text('Create Account'),
                )
              : RealmButton.outline(
                  key: const ValueKey('corsair_auth_mode_register'),
                  onPressed: enabled ? onSelectRegister : null,
                  child: const Text('Create Account'),
                ),
        ),
      ),
    ],
  );
}
