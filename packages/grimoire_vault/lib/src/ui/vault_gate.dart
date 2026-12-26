import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/vault_cubit.dart';
import 'vault_form.dart';

/// Shows the notes once the vault is open, and before that what it takes to
/// open it or to set it up.
///
/// Needs a [VaultCubit] above it.
class VaultGate extends StatelessWidget {
  /// Creates a gate in front of what [builder] makes of the open vault.
  const VaultGate({required this.builder, super.key});

  /// Shows the notes of the store.
  final Widget Function(BuildContext context, LocalVaultStore store) builder;

  @override
  Widget build(BuildContext context) => BlocConsumer<VaultCubit, VaultState>(
    listenWhen: (before, now) => before is VaultOpen && now is! VaultOpen,
    listener: (context, _) {
      // No dialog with a note in it stays on top.
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.isFirst);
      RealmToasts.of(context).clear();
    },
    builder: (context, state) => switch (state) {
      VaultOpen(:final store) => KeyedSubtree(
        key: ObjectKey(store),
        child: builder(context, store),
      ),
      VaultLoading() => const RealmPage(
        child: Center(child: RealmSpinner(semanticsLabel: 'Loading')),
      ),
      VaultFailure() => const _Page(child: _Failure()),
      VaultMissing(:final isBusy, :final problem) => _Page(
        child: VaultForm(
          title: 'Choose a passphrase for your notes',
          intro:
              'Your notes are locked with it before they leave this device, so '
              'the server cannot read them. It is not the password that you '
              'sign in with, and nobody can reset it for you.',
          fields: const [.newPassphrase],
          submitLabel: 'Continue',
          isBusy: isBusy,
          problem: problem,
          onSubmit: (values) => context.read<VaultCubit>().create(
            values[VaultField.newPassphrase]!,
          ),
        ),
      ),
      VaultRecoveryKeyShown(:final recoveryKey) => _Page(
        child: _RecoveryKey(recoveryKey),
      ),
      VaultLocked() => _Page(child: _Unlock(state)),
    },
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => RealmPage(
    child: ForestScene(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: RealmCard(
                child: Padding(padding: const EdgeInsets.all(20), child: child),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Failure extends StatelessWidget {
  const _Failure();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: .min,
    spacing: 16,
    children: [
      const Text(
        'We could not reach the server, so your notes cannot be opened now.',
        textAlign: .center,
      ),
      Semantics(
        identifier: 'grimoire_vault_retry_button',
        child: RealmButton(
          key: const ValueKey('grimoire_vault_retry_button'),
          onPressed: context.read<VaultCubit>().load,
          child: const Text('Try again'),
        ),
      ),
    ],
  );
}

class _Unlock extends StatefulWidget {
  const _Unlock(this.state);

  final VaultLocked state;

  @override
  State<_Unlock> createState() => _UnlockState();
}

class _UnlockState extends State<_Unlock> {
  bool _isRecovering = false;

  /// Whether the last try was made with the form that is shown now.
  bool _isTried = false;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<VaultCubit>();
    final problem = _isTried ? widget.state.problem : null;
    void send(Future<void> Function() run) {
      setState(() => _isTried = true);
      unawaited(run());
    }

    final other = Semantics(
      identifier: 'grimoire_vault_recover_button',
      child: RealmButton.quiet(
        key: const ValueKey('grimoire_vault_recover_button'),
        onPressed: widget.state.isBusy
            ? null
            : () => setState(() {
                _isRecovering = !_isRecovering;
                _isTried = false;
              }),
        child: Text(_isRecovering ? 'Back' : 'I forgot my passphrase'),
      ),
    );
    return _isRecovering
        ? VaultForm(
            key: const ValueKey('grimoire_vault_recover_form'),
            title: 'Open your notes with the recovery key',
            intro:
                'You wrote it down when you set up your notes. It keeps '
                'working, and the new passphrase replaces the old one.',
            fields: const [.recoveryKey, .newPassphrase],
            submitLabel: 'Open notes',
            isBusy: widget.state.isBusy,
            problem: problem,
            onSubmit: (values) => send(
              () => cubit.recover(
                values[VaultField.recoveryKey]!,
                values[VaultField.newPassphrase]!,
              ),
            ),
            other: other,
          )
        : VaultForm(
            key: const ValueKey('grimoire_vault_unlock_form'),
            title: 'Unlock your notes',
            intro: 'Enter the passphrase of your notes.',
            fields: const [.passphrase],
            submitLabel: 'Unlock',
            isBusy: widget.state.isBusy,
            problem: problem,
            onSubmit: (values) =>
                send(() => cubit.unlock(values[VaultField.passphrase]!)),
            other: other,
          );
  }
}

class _RecoveryKey extends StatefulWidget {
  const _RecoveryKey(this.recoveryKey);

  final String recoveryKey;

  @override
  State<_RecoveryKey> createState() => _RecoveryKeyState();
}

class _RecoveryKeyState extends State<_RecoveryKey> {
  bool _isWrittenDown = false;

  Future<void> _copy() async {
    final toasts = RealmToasts.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: widget.recoveryKey));
      toasts.show('The recovery key is copied.');
    } on PlatformException {
      toasts.show('This browser does not allow copying. Write it down.');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Two groups in a line, so that nobody loses their place while they write.
    final groups = widget.recoveryKey.split('-');
    final lines = [
      for (var i = 0; i < groups.length; i += 2)
        groups.skip(i).take(2).join('-'),
    ];
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Write down your recovery key',
            style: context.texts.heading,
          ),
        ),
        const Text(
          'It opens your notes if you forget the passphrase. Without both, your '
          'notes are lost for good. Keep it on paper or in a password manager. '
          'This is the only time you see it.',
        ),
        Semantics(
          identifier: 'grimoire_vault_recovery_key',
          child: RealmSelectableText(
            lines.join('-\n'),
            key: const ValueKey('grimoire_vault_recovery_key'),
            style: context.texts.figure.copyWith(
              letterSpacing: 2,
              fontFeatures: const [.tabularFigures(), .slashedZero()],
            ),
          ),
        ),
        Semantics(
          identifier: 'grimoire_vault_copy_button',
          child: RealmButton.soft(
            key: const ValueKey('grimoire_vault_copy_button'),
            icon: const Icon(RealmIcons.copy),
            onPressed: _copy,
            child: const Text('Copy'),
          ),
        ),
        Semantics(
          identifier: 'grimoire_vault_written_down',
          child: RealmCheckTile(
            key: const ValueKey('grimoire_vault_written_down'),
            padding: EdgeInsets.zero,
            title: const Text('I have put it somewhere safe'),
            value: _isWrittenDown,
            onChanged: (value) => setState(() => _isWrittenDown = value),
          ),
        ),
        Semantics(
          identifier: 'grimoire_vault_confirm_button',
          child: RealmButton(
            key: const ValueKey('grimoire_vault_confirm_button'),
            onPressed: _isWrittenDown
                ? context.read<VaultCubit>().confirmRecoveryKey
                : null,
            child: const Text('Go to my notes'),
          ),
        ),
      ],
    );
  }
}
