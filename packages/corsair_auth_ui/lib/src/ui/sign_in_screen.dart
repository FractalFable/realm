import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';

import '../cubit/player_auth_cubit.dart';
import '../cubit/player_auth_state.dart';
import 'auth_validation.dart';

/// Responsive sign-in and optional self-registration screen for Corsair.
///
/// Expects a [PlayerAuthCubit] above it in the widget tree. When the server's
/// [CorsairConfigDto.registrationMode] is [RegistrationMode.open], players can
/// toggle between Sign In and Create Account; otherwise an invite-only notice
/// is shown and registration is disabled.
class CorsairSignInScreen extends StatefulWidget {
  /// Creates a Corsair sign-in screen.
  ///
  /// Pass [onContinueSolo] to show an optional "Play Solo Offline" button.
  const CorsairSignInScreen({
    super.key,
    this.onContinueSolo,
    this.title = 'Corsair',
  });

  /// Invoked when the player chooses to continue in solo offline mode.
  final VoidCallback? onContinueSolo;

  /// Heading displayed at the top of the card.
  final String title;

  @override
  State<CorsairSignInScreen> createState() => _CorsairSignInScreenState();
}

class _CorsairSignInScreenState extends State<CorsairSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _handleController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocus = FocusNode();
  final _handleFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _createAccountMode = false;
  bool _passwordVisible = false;

  @override
  void dispose() {
    _emailController.dispose();
    _handleController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _handleFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _setMode({required bool createAccount}) {
    if (_createAccountMode == createAccount) {
      return;
    }
    setState(() {
      _createAccountMode = createAccount;
    });
    _formKey.currentState?.reset();
    context.read<PlayerAuthCubit>().clearMessages();
  }

  void _submit(PlayerAuthSignedOut state) {
    final isRegistering =
        _createAccountMode && state.config.registrationMode == .open;
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final cubit = context.read<PlayerAuthCubit>();
    if (isRegistering) {
      unawaited(
        cubit.register(
          email: _emailController.text,
          password: _passwordController.text,
          handle: _handleController.text,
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
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
        builder: (context, state) => switch (state) {
          PlayerAuthLoading() => const Center(
            child: CircularProgressIndicator(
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
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                Text(
                  'Your player session is active.',
                  style: Theme.of(context).textTheme.bodyMedium,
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
                child: Card(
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final registrationOpen = state.config.registrationMode == .open;
    final isRegistering = registrationOpen && _createAccountMode;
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
                style: theme.textTheme.headlineMedium,
                textAlign: .center,
              ),
            ),
            Text(
              isRegistering
                  ? 'Create a player account to save decks and play online.'
                  : 'Sign in with your player account.',
              style: theme.textTheme.bodyMedium,
              textAlign: .center,
            ),
            if (registrationOpen)
              _ModeToggle(
                isRegistering: isRegistering,
                enabled: !isBusy,
                onSelectSignIn: () => _setMode(createAccount: false),
                onSelectRegister: () => _setMode(createAccount: true),
              )
            else
              DecoratedBox(
                key: const ValueKey('corsair_auth_invite_only_note'),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: .start,
                    spacing: 10,
                    children: [
                      Icon(
                        Icons.lock_outline,
                        color: scheme.onSurface,
                        size: 20,
                      ),
                      Expanded(
                        child: Text(
                          'New accounts are invite-only on this server. '
                          'Sign in with an invited account or contact your '
                          'server operator.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Semantics(
              identifier: 'corsair_auth_email_field',
              label: 'Email address',
              child: TextFormField(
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
                onFieldSubmitted: (_) {
                  if (isRegistering) {
                    _handleFocus.requestFocus();
                  } else {
                    _passwordFocus.requestFocus();
                  }
                },
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Email',
                ),
              ),
            ),
            if (isRegistering)
              Semantics(
                identifier: 'corsair_auth_handle_field',
                label: 'Player handle',
                child: TextFormField(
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
                  onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Player handle',
                    helperText: '$minHandleLength–$maxHandleLength characters',
                  ),
                ),
              ),
            Semantics(
              identifier: 'corsair_auth_password_field',
              label: 'Password',
              child: TextFormField(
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
                onFieldSubmitted: (_) => _submit(state),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: 'Password',
                  helperText:
                      '$minPasswordLength–$maxPasswordLength characters',
                  errorMaxLines: 2,
                  suffixIcon: Semantics(
                    identifier: 'corsair_auth_password_visibility_button',
                    child: IconButton(
                      key: const ValueKey(
                        'corsair_auth_password_visibility_button',
                      ),
                      tooltip: _passwordVisible
                          ? 'Hide password'
                          : 'Show password',
                      icon: Icon(
                        _passwordVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () =>
                          setState(() => _passwordVisible = !_passwordVisible),
                    ),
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
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ),
            Semantics(
              identifier: 'corsair_auth_submit_button',
              child: FilledButton(
                key: const ValueKey('corsair_auth_submit_button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: isBusy ? null : () => _submit(state),
                child: isBusy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: 'Submitting authentication request',
                        ),
                      )
                    : Text(isRegistering ? 'Create Account' : 'Sign In'),
              ),
            ),
            if (widget.onContinueSolo case final onContinueSolo?) ...[
              const Divider(),
              Semantics(
                identifier: 'corsair_auth_solo_button',
                child: OutlinedButton.icon(
                  key: const ValueKey('corsair_auth_solo_button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: isBusy ? null : onContinueSolo,
                  icon: const Icon(Icons.offline_bolt_outlined),
                  label: const Text('Play Solo Offline'),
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
              ? FilledButton.tonal(
                  key: const ValueKey('corsair_auth_mode_sign_in'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: enabled ? onSelectSignIn : null,
                  child: const Text('Sign In'),
                )
              : OutlinedButton(
                  key: const ValueKey('corsair_auth_mode_sign_in'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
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
              ? FilledButton.tonal(
                  key: const ValueKey('corsair_auth_mode_register'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: enabled ? onSelectRegister : null,
                  child: const Text('Create Account'),
                )
              : OutlinedButton(
                  key: const ValueKey('corsair_auth_mode_register'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: enabled ? onSelectRegister : null,
                  child: const Text('Create Account'),
                ),
        ),
      ),
    ],
  );
}
