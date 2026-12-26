import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/checklists_cubit.dart';
import '../cubit/checklists_state.dart';
import '../cubit/current_round.dart';
import 'checklist_controls.dart';
import 'checklists_strings.dart';

/// One checklist that staff can tick off now. Needs a [ChecklistsCubit] above
/// it.
class RoundCard extends StatelessWidget {
  /// Creates the card of [round], as it is in [ready].
  const RoundCard({
    required this.round,
    required this.ready,
    this.menu,
    super.key,
  });

  /// What to do, and by when.
  final CurrentRound round;

  /// Everything that is known.
  final ChecklistsReady ready;

  /// Opens what an admin can do with the checklist.
  final Widget? menu;

  Future<void> _tick(
    BuildContext context,
    String task, {
    required bool isDone,
  }) async {
    final strings = ChecklistsStrings.of(context);
    final toasts = RealmToasts.of(context);
    final error = await context.read<ChecklistsCubit>().tick(
      round,
      task,
      isDone: isDone,
    );
    // The app checks who is signed in after a refusal.
    if (error != null && !isRefusal(error)) {
      say(toasts, strings.explain(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ChecklistsStrings.of(context);
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final name = round.checklist.name;
    return RealmCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: checklistControl(
        'open_$name',
        (key) => RealmExpansion(
          key: key,
          // What is done takes no space, but can still be taken back.
          isOpen: !round.isDone,
          trailing: menu,
          title: Text(name, style: texts.name),
          subtitle: Text(
            strings.progress(round, now: ready.now),
            style: round.isLate ? TextStyle(color: colors.danger) : null,
          ),
          children: [
            for (final task in round.checklist.tasks)
              _task(context, strings, name, task),
          ],
        ),
      ),
    );
  }

  Widget _task(
    BuildContext context,
    ChecklistsStrings strings,
    String name,
    String task,
  ) {
    final sending = ready.sending[round.keyOf(task)];
    final tick = round.ticks[task];
    final isDone = sending ?? tick != null;
    return checklistControl(
      'task_${name}_$task',
      (key) => RealmCheckTile(
        key: key,
        value: isDone,
        title: Text(task),
        subtitle: tick == null
            ? null
            : Text(
                [
                  ?tick.doneBy,
                  strings.time(
                    wallClock(tick.doneAt.toLocal()),
                    now: ready.now,
                  ),
                ].join(' · '),
              ),
        onChanged: sending != null
            ? null
            : (_) => _tick(context, task, isDone: !isDone),
      ),
    );
  }
}
