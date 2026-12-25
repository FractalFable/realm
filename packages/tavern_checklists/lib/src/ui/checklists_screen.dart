import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/checklists_cubit.dart';
import '../cubit/checklists_state.dart';
import '../cubit/current_round.dart';
import 'checklist_controls.dart';
import 'checklist_day_view.dart';
import 'checklist_form.dart';
import 'checklist_menu.dart';
import 'checklists_strings.dart';
import 'round_card.dart';

/// What staff have to do: first what is due now, then what is done, and then
/// when the other checklists begin. Needs a [ChecklistsCubit] above it.
class ChecklistsScreen extends StatelessWidget {
  /// Creates the screen for an admin, or for someone else.
  const ChecklistsScreen({required this.isAdmin, super.key});

  /// Whether to show what only admins can do. The server checks it too.
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = ChecklistsStrings.of(context);
    final cubit = context.watch<ChecklistsCubit>();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          children: [
            Semantics(
              header: true,
              child: Text(
                strings.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (cubit.state is ChecklistsReady)
              Wrap(
                spacing: 8,
                children: [
                  checklistControl(
                    'history_button',
                    (key) => TextButton.icon(
                      key: key,
                      icon: const Icon(Icons.history),
                      label: Text(strings.history),
                      onPressed: () => showHistory(context),
                    ),
                  ),
                  if (isAdmin)
                    checklistControl(
                      'add_button',
                      (key) => FilledButton.icon(
                        key: key,
                        icon: const Icon(Icons.add),
                        label: Text(strings.add),
                        onPressed: () => editChecklist(context),
                      ),
                    ),
                ],
              ),
          ],
        ),
        Expanded(
          child: switch (cubit.state) {
            ChecklistsLoading() => Center(
              child: CircularProgressIndicator(semanticsLabel: strings.loading),
            ),
            ChecklistsFailure(:final error) => Center(
              child: Column(
                mainAxisSize: .min,
                spacing: 16,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(strings.explain(error), textAlign: .center),
                  ),
                  checklistControl(
                    'retry_button',
                    (key) => FilledButton(
                      key: key,
                      onPressed: cubit.retry,
                      child: Text(strings.retry),
                    ),
                  ),
                ],
              ),
            ),
            final ChecklistsReady ready => _list(context, ready, strings),
          },
        ),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    ChecklistsReady ready,
    ChecklistsStrings strings,
  ) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final due = [...ready.current.where((round) => !round.isDone)];
    final done = [...ready.current.where((round) => round.isDone)];
    Widget card(CurrentRound round) => RoundCard(
      // A new round starts open.
      key: ValueKey((round.checklist.id, round.round, round.isDone)),
      round: round,
      ready: ready,
      menu: isAdmin ? ChecklistMenu(round.checklist) : null,
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(text, style: textTheme.titleMedium),
      ),
    );
    return Align(
      alignment: .topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          key: const ValueKey('tavern_checklists_list'),
          children: [
            if (ready.isOutdated)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    strings.outdated,
                    style: TextStyle(color: colorScheme.error),
                  ),
                ),
              ),
            if (due.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  ready.all.checklists.isEmpty
                      ? (isAdmin ? strings.emptyAdmin : strings.empty)
                      : strings.nothingDue,
                ),
              ),
            ...due.map(card),
            if (done.isNotEmpty) heading(strings.done),
            ...done.map(card),
            if (ready.later.isNotEmpty) heading(strings.later),
            for (final (checklist, round) in ready.later)
              ListTile(
                key: ValueKey('later ${checklist.id}'),
                title: Text(checklist.name),
                subtitle: Text(strings.from(round.startsAt, now: ready.now)),
                trailing: isAdmin ? ChecklistMenu(checklist) : null,
              ),
          ],
        ),
      ),
    );
  }
}
