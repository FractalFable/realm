import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_ui/realm_ui.dart';

enum _Action { passphrase, recoveryKey, password, signOut }

/// Changes what opens the notes and the account, and signs out.
class AccountMenu extends StatelessWidget {
  /// Creates a button for the top bar.
  const AccountMenu({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'grimoire_account_menu',
    child: RealmMenuButton<_Action>(
      key: const ValueKey('grimoire_account_menu'),
      tooltip: 'Account',
      options: const [
        RealmOption(
          value: .passphrase,
          key: ValueKey('grimoire_change_passphrase'),
          identifier: 'grimoire_change_passphrase',
          icon: Icon(RealmIcons.lock),
          child: Text('Change passphrase'),
        ),
        RealmOption(
          value: .recoveryKey,
          key: ValueKey('grimoire_new_recovery_key'),
          identifier: 'grimoire_new_recovery_key',
          icon: Icon(RealmIcons.key),
          child: Text('New recovery key'),
        ),
        RealmOption(
          value: .password,
          key: ValueKey('grimoire_change_password'),
          identifier: 'grimoire_change_password',
          icon: Icon(RealmIcons.password),
          child: Text('Change sign-in password'),
        ),
        RealmOption(
          value: .signOut,
          key: ValueKey('grimoire_sign_out'),
          identifier: 'grimoire_sign_out',
          icon: Icon(RealmIcons.signOut),
          child: Text('Sign out'),
        ),
      ],
      onSelected: (action) => switch (action) {
        .passphrase => unawaited(showVaultKeysDialog(context)),
        .recoveryKey => unawaited(
          showVaultKeysDialog(context, newRecoveryKey: true),
        ),
        .password => unawaited(showChangePassword(context)),
        .signOut => unawaited(_signOut(context)),
      },
    ),
  );

  static Future<void> _signOut(BuildContext context) async {
    // The server only takes notes from someone who is signed in.
    await context.read<GrimoireWorkspaceCubit>().finish();
    if (context.mounted) {
      await signOutHere(context);
    }
  }
}
