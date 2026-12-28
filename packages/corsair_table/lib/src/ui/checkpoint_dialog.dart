import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/checkpoint.dart';
import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';

/// Sets a checkpoint at what the player sees at [cubit]'s table, and says so. It
/// is also in a report of a problem, which is all that it is for once the match
/// is over.
void markMoment(BuildContext context, TableCubit cubit) {
  final table = cubit.state;
  if (!cubit.canMarkMoment || table is! TableActive) {
    return;
  }
  if (table.mode == .online) {
    unawaited(_markOnline(context, cubit));
    return;
  }
  final isSet = cubit.markMoment();
  RealmToasts.of(context).show(
    !isSet
        ? 'This match has no room for more checkpoints.'
        : table.projectedState.isGameOver
        ? 'Marked for your report.'
        : table.isTry
        ? 'Checkpoint set.'
        : 'Checkpoint set. You can go back to it when the match is over.',
  );
}

Future<void> _markOnline(BuildContext context, TableCubit cubit) async {
  final toasts = RealmToasts.of(context);
  final problem = await cubit.markOnlineMoment();
  toasts.show(
    problem == null
        ? 'Checkpoint set. Only you can see it, in the replay after the match.'
        : 'No checkpoint was set. $problem',
  );
}

/// Goes to a checkpoint of the replay that is open, or lets the player choose
/// one of several.
Future<void> showReplayCheckpoints(
  BuildContext context,
  TableCubit cubit,
) async {
  cubit.pauseReplay();
  final checkpoints = cubit.replayCheckpoints();
  if (checkpoints.isEmpty) {
    return;
  }
  final table = cubit.state as TableActive;
  final record = table.replayRecord;
  final chosen = checkpoints.length == 1
      ? checkpoints.single
      : await showRealmDialog<Checkpoint>(
          context: context,
          builder: (_) => _CheckpointDialog(
            title: 'Go to which checkpoint?',
            checkpoints: checkpoints,
            isNewestFirst: false,
            words: cubit.catalog.words,
            // They count the Life from the bottom of the table.
            own: table.hadBothSides ? table.bottomHandle : 'you',
            opponent: table.hadBothSides ? table.topHandle : 'opponent',
          ),
        );
  // Another replay can be open by now.
  if (chosen == null || cubit.isClosed) {
    return;
  }
  if (cubit.state case TableActive(mode: .replay, :final replayRecord)
      when identical(replayRecord, record)) {
    cubit.seekReplay(chosen.replayStep);
  }
}

/// Goes back to the checkpoint of [cubit]'s table, or lets the player choose
/// one of several.
Future<void> goBackToCheckpoint(BuildContext context, TableCubit cubit) async {
  final toasts = RealmToasts.of(context);
  final checkpoints = cubit.checkpoints;
  final (own, opponent) = switch (cubit.state) {
    TableActive(mode: .bothSides, :final p1Handle, :final p2Handle) => (
      p1Handle,
      p2Handle,
    ),
    _ => ('you', 'opponent'),
  };
  final chosen = checkpoints.length == 1
      ? checkpoints.single
      : await showRealmDialog<Checkpoint>(
          context: context,
          builder: (_) => _CheckpointDialog(
            checkpoints: checkpoints.reversed.toList(),
            words: cubit.catalog.words,
            own: own,
            opponent: opponent,
          ),
        );
  if (chosen == null || cubit.isClosed || !cubit.canGoBackToCheckpoint) {
    return;
  }
  cubit.backToCheckpoint(chosen);
  toasts.show(
    'Back at your checkpoint. Your match keeps its result, and this try does '
    'not count.',
  );
}

class const _CheckpointDialog({
  required final List<Checkpoint> checkpoints,
  required final GameWords words,

  /// Whose Life the checkpoints name.
  required final String own,
  required final String opponent,
  final String title = 'Back to which checkpoint?',
  final bool isNewestFirst = true,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_checkpoint_dialog'),
    title: Text(title),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          for (final (i, checkpoint) in checkpoints.indexed)
            Semantics(
              identifier: 'corsair_checkpoint_$i',
              child: RealmTile(
                key: ValueKey('corsair_checkpoint_$i'),
                padding: const .symmetric(horizontal: 8),
                leading: const Icon(RealmIcons.flagPennant),
                title: Text(
                  'Checkpoint ${isNewestFirst ? checkpoints.length - i : i + 1} · '
                  '${checkpoint.turn == 0 ? 'before the first turn' : 'turn ${checkpoint.turn}'}',
                ),
                subtitle: Text(
                  '${words.life}: $own ${checkpoint.ownLife}, $opponent '
                  '${checkpoint.opponentLife}',
                ),
                onPressed: () => Navigator.of(context).pop(checkpoint),
              ),
            ),
        ],
      ),
    ),
    actions: [
      RealmButton.quiet(
        key: const ValueKey('corsair_checkpoint_cancel'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ],
  );
}
