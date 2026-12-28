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

/// Goes back to the checkpoint of [cubit]'s table, or lets the player choose
/// one of several.
Future<void> goBackToCheckpoint(BuildContext context, TableCubit cubit) async {
  final toasts = RealmToasts.of(context);
  final checkpoints = cubit.checkpoints;
  final chosen = checkpoints.length == 1
      ? checkpoints.single
      : await showRealmDialog<Checkpoint>(
          context: context,
          builder: (_) => _CheckpointDialog(
            checkpoints: checkpoints.reversed.toList(),
            words: cubit.catalog.words,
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
  /// The newest first.
  required final List<Checkpoint> checkpoints,
  required final GameWords words,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_checkpoint_dialog'),
    title: const Text('Back to which checkpoint?'),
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
                  'Checkpoint ${checkpoints.length - i} · '
                  '${checkpoint.turn == 0 ? 'before the first turn' : 'turn ${checkpoint.turn}'}',
                ),
                subtitle: Text(
                  '${words.life}: you ${checkpoint.ownLife}, opponent '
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
