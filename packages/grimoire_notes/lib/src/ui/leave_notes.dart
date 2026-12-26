import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// The notes that somebody is leaving now.
final _leaving = Expando<bool>();

/// Saves everything before the notes are closed. Returns whether they may be:
/// if text would be lost, the person decides.
///
/// Needs a [GrimoireWorkspaceCubit] above [context].
Future<bool> mayLeaveNotes(BuildContext context) async {
  final cubit = context.read<GrimoireWorkspaceCubit>();
  if (_leaving[cubit] ?? false) {
    return false; // The first tap is still at it.
  }
  _leaving[cubit] = true;
  final toasts = RealmToasts.of(context);
  // On a bad connection this can take a minute, so say what goes on.
  final slow = Timer(const Duration(milliseconds: 500), () {
    if (context.mounted) {
      toasts.show('Saving your notes first. Please wait.');
    }
  });
  try {
    if (await cubit.finish()) {
      return context.mounted;
    }
    slow.cancel();
    if (!context.mounted) {
      return false;
    }
    toasts.clear();
    return await showRealmDialog<bool>(
          context: context,
          builder: (context) => RealmDialog(
            title: const Text('Some text is not saved'),
            content: const Text(
              'It is only on this page, and will be gone if you leave now. '
              'Copy it first, or stay until it is saved.',
            ),
            actions: [
              Semantics(
                identifier: 'grimoire_leave_anyway',
                child: RealmButton.danger(
                  key: const ValueKey('grimoire_leave_anyway'),
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Leave without it'),
                ),
              ),
              Semantics(
                identifier: 'grimoire_stay',
                child: RealmButton(
                  key: const ValueKey('grimoire_stay'),
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Stay'),
                ),
              ),
            ],
          ),
        ) ??
        false;
  } finally {
    slow.cancel();
    _leaving[cubit] = null;
  }
}
