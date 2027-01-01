import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'kept_runs.dart';
import 'notice_plate.dart';

/// How far this device and the account of the player are.
class AccountProgress extends ChangeNotifier {
  /// Whether the account has everything.
  SyncStatus get status => _status;
  SyncStatus _status = const SyncSignedOut();
  set status(SyncStatus value) {
    if (value.runtimeType == _status.runtimeType && value is! SyncIncomplete) {
      return;
    }
    _status = value;
    notifyListeners();
  }

  /// Something has come from the account.
  void hasCome() => notifyListeners();
}

/// Gives the [AccountProgress] to the pages in its child.
class const AccountProgressScope({
  required AccountProgress progress,
  required super.child,
  super.key,
}) extends InheritedNotifier<AccountProgress> {
  this : super(notifier: progress);

  /// `null` without a server. The caller is built again when something comes
  /// from the account.
  static AccountProgress? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AccountProgressScope>()
      ?.notifier;
}

/// Says in the settings whether the account has everything.
class const AccountProgressTile({
  required final AccountProgress progress,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final (title, text, icon) = switch (progress.status) {
      SyncSignedOut() => (
        'Only on this device',
        'Sign in to have your progress on all of your devices.',
        RealmIcons.info,
      ),
      SyncStarting() => (
        'Comparing with your account',
        'This takes a moment.',
        RealmIcons.refresh,
      ),
      SyncDone() => (
        'Saved in your account',
        'Voyage, arena, tournaments against bots, the Learning Path, results, '
            'and unfinished matches are on all of your devices.',
        RealmIcons.check,
      ),
      SyncWaiting() => (
        'Waiting for the server',
        'Everything is safe on this device, and goes to your account later.',
        RealmIcons.info,
      ),
      SyncIncomplete(isTooOld: true) => (
        'This version is too old for some of it',
        'Another device has a newer version of the app. Update this one.',
        RealmIcons.warning,
      ),
      SyncIncomplete(isDeviceFull: true) => (
        'This device is full',
        'Not everything from your account fits on it.',
        RealmIcons.warning,
      ),
      SyncIncomplete(:final refusal) => (
        'Your account does not have everything',
        refusal ?? 'Some of it stays on this device.',
        RealmIcons.warning,
      ),
    };
    return Semantics(
      identifier: 'corsair_settings_account',
      child: RealmTile(
        key: const ValueKey('corsair_settings_account'),
        padding: .zero,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(text),
      ),
    );
  }
}

/// Those of [runs] that were begun on another device and wait, each with a way
/// to go on with it.
class const WaitingRuns({
  required final KeptRuns runs,

  /// Knows what the Leaders are called.
  required final CardCatalog catalog,

  /// Called with the name of [runs] after the player chose.
  required final void Function(Set<String> names) onChanged,
  super.key,
}) extends StatelessWidget {
  List<KeptRun> _others() {
    try {
      return runs.others;
      // From another version.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return const [];
    }
  }

  /// Such as "a voyage in sea 2, with 3 wins, as Deckhand (EX01-003)".
  String _labelOf(KeptRun run) => switch (run.leaderId) {
    final id? => '${run.label}, as ${catalog[id]?.nameWithId ?? id}',
    null => run.label,
  };

  Future<void> _delete(BuildContext context, KeptRun run) async {
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        key: const ValueKey('corsair_waiting_delete_dialog'),
        title: Text('Delete this ${runs.title}?'),
        content: Text(
          'It is ${_labelOf(run)}. It is gone on all of your devices.',
        ),
        actions: [
          NamedButton(
            name: 'corsair_waiting_keep',
            label: 'Keep',
            kind: RealmButton.quiet,
            onPressed: () => Navigator.pop(context, false),
          ),
          NamedButton(
            name: 'corsair_waiting_confirm_delete',
            label: 'Delete',
            kind: RealmButton.danger,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      runs.drop(run.id);
      onChanged({runs.name});
    }
  }

  void _switch(BuildContext context, KeptRun run) {
    try {
      if (runs.switchTo(run.id)) {
        onChanged({runs.name});
      } else {
        RealmToasts.of(context).show('There is no room left on this device.');
      }
    } on FormatException {
      RealmToasts.of(context).show('Update the app to do this.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: .min,
    children: [
      for (final (index, run) in _others().indexed)
        NoticePlate(
          key: ValueKey('corsair_waiting_${runs.name}_$index'),
          text: 'Another ${runs.title} of yours waits: ${_labelOf(run)}.',
          actions: [
            NamedButton(
              name: 'corsair_waiting_${runs.name}_${index}_switch',
              label: 'Switch to It',
              onPressed: () => _switch(context, run),
            ),
            NamedButton(
              name: 'corsair_waiting_${runs.name}_${index}_delete',
              label: 'Delete',
              kind: RealmButton.quiet,
              onPressed: () => unawaited(_delete(context, run)),
            ),
          ],
        ),
    ],
  );
}
