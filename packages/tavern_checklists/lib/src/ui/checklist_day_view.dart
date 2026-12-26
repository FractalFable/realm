import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/checklist_day_cubit.dart';
import '../cubit/checklists_cubit.dart';
import '../cubit/past_round.dart';
import 'checklist_controls.dart';
import 'checklists_strings.dart';

/// Opens what was done on earlier days. Needs a [ChecklistsCubit] above
/// [context].
Future<void> showHistory(BuildContext context) {
  final checklists = context.read<ChecklistsCubit>();
  return showRealmPage(
    context: context,
    canDismiss: true,
    builder: (context) {
      final strings = ChecklistsStrings.of(context);
      return RealmPage(
        key: const ValueKey('tavern_checklists_history_dialog'),
        topBar: RealmTopBar(
          title: Text(strings.history),
          leading: checklistControl(
            'close_history_button',
            (key) => RealmIconButton(
              key: key,
              tooltip: strings.close,
              icon: const Icon(RealmIcons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: BlocProvider(
            create: (_) {
              final history = checklists.history();
              unawaited(history.show());
              return history;
            },
            child: const ChecklistDayView(),
          ),
        ),
      );
    },
  );
}

/// Who has done what on one day. Needs a [ChecklistDayCubit] above it.
class ChecklistDayView extends StatelessWidget {
  /// Creates the view.
  const ChecklistDayView({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = ChecklistsStrings.of(context);
    final cubit = context.watch<ChecklistDayCubit>();
    Widget arrow(String id, String label, IconData icon, int days, bool isOn) =>
        checklistControl(
          '${id}_day_button',
          (key) => RealmIconButton(
            key: key,
            tooltip: label,
            icon: Icon(icon),
            onPressed: isOn ? () => cubit.move(days) : null,
          ),
        );
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Row(
          children: [
            arrow(
              'previous',
              strings.previousDay,
              RealmIcons.chevronLeft,
              -1,
              cubit.hasPrevious,
            ),
            // Without nodes of their own, screen readers miss texts in a dialog.
            Flexible(
              child: Semantics(
                container: true,
                child: Text(
                  strings.date(cubit.state.day),
                  style: context.texts.name,
                ),
              ),
            ),
            arrow(
              'next',
              strings.nextDayButton,
              RealmIcons.chevronRight,
              1,
              cubit.hasNext,
            ),
          ],
        ),
        Expanded(
          child: switch (cubit.state) {
            ChecklistDayLoading() => Center(
              child: RealmSpinner(semanticsLabel: strings.loading),
            ),
            ChecklistDayFailure(:final error) => Center(
              child: Column(
                mainAxisSize: .min,
                spacing: 16,
                children: [
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(strings.explain(error), textAlign: .center),
                  ),
                  checklistControl(
                    'retry_day_button',
                    (key) => RealmButton(
                      key: key,
                      onPressed: cubit.show,
                      child: Text(strings.retry),
                    ),
                  ),
                ],
              ),
            ),
            ChecklistDayReady(rounds: []) => Semantics(
              container: true,
              liveRegion: true,
              child: Text(strings.nothingThatDay),
            ),
            ChecklistDayReady(:final rounds, :final day) => ListView(
              children: [
                for (final round in rounds) _card(context, strings, day, round),
              ],
            ),
          },
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context,
    ChecklistsStrings strings,
    DateTime day,
    PastRound round,
  ) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Align(
      alignment: .topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RealmCard(
          margin: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              RealmTile(
                title: Text(round.name, style: texts.name),
                subtitle: Text(strings.from(round.startsAt, now: day)),
              ),
              for (final (task, tick) in round.tasks)
                RealmTile(
                  leading: tick == null
                      ? Icon(RealmIcons.close, color: colors.danger)
                      : const Icon(RealmIcons.check),
                  title: Text(task),
                  subtitle: Text(
                    tick == null
                        ? strings.notDone
                        : [
                            ?tick.doneBy,
                            strings.time(
                              wallClock(tick.doneAt.toLocal()),
                              now: day,
                            ),
                          ].join(' · '),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
