import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/vault_cubit.dart';
import 'vault_form.dart';

/// Lets the person change the passphrase of the open vault, or with
/// [newRecoveryKey] get another recovery key. Needs a [VaultCubit] above
/// [context].
Future<void> showVaultKeysDialog(
  BuildContext context, {
  bool newRecoveryKey = false,
}) async {
  final cubit = context.read<VaultCubit>();
  final toasts = RealmToasts.of(context);
  final isChanged = await showRealmDialog<bool>(
    context: context,
    builder: (_) => _KeysDialog(cubit, newRecoveryKey: newRecoveryKey),
  );
  if (isChanged ?? false) {
    toasts.show('Your passphrase is changed.');
  }
}

class _KeysDialog extends StatefulWidget {
  const _KeysDialog(this.cubit, {required this.newRecoveryKey});

  final VaultCubit cubit;
  final bool newRecoveryKey;

  @override
  State<_KeysDialog> createState() => _KeysDialogState();
}

class _KeysDialogState extends State<_KeysDialog> {
  bool _isBusy = false;
  VaultProblem? _problem;

  Future<void> _send(Map<VaultField, String> values) async {
    setState(() => _isBusy = true);
    final problem = await widget.cubit.changeKeys(
      current: values[VaultField.passphrase]!,
      newPassphrase: values[VaultField.newPassphrase],
      newRecoveryKey: widget.newRecoveryKey,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _isBusy = false;
      _problem = problem;
    });
    // With a new recovery key, the gate has closed this to show it.
    if (problem == null && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context, !widget.newRecoveryKey);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_isBusy, // The server may be changing the keys already.
    child: RealmDialogFrame(
      key: const ValueKey('grimoire_vault_keys_dialog'),
      maxWidth: 448,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: VaultForm(
          title: widget.newRecoveryKey
              ? 'Get a new recovery key'
              : 'Change passphrase',
          intro: widget.newRecoveryKey
              ? 'The old recovery key stops working. Do this if you lost it, or '
                    'if somebody else may have seen it.'
              : 'Other devices ask for the new passphrase the next time that '
                    'they open your notes. The recovery key stays the same.',
          fields: [.passphrase, if (!widget.newRecoveryKey) .newPassphrase],
          submitLabel: widget.newRecoveryKey ? 'Continue' : 'Save',
          isBusy: _isBusy,
          problem: _problem,
          onSubmit: (values) => unawaited(_send(values)),
          other: Semantics(
            identifier: 'grimoire_vault_cancel_button',
            child: RealmButton.quiet(
              key: const ValueKey('grimoire_vault_cancel_button'),
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ),
        ),
      ),
    ),
  );
}
