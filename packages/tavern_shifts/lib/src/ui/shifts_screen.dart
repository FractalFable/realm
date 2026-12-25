import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/shifts_cubit.dart';
import 'shift_controls.dart';
import 'shift_dialogs.dart';
import 'shift_types_dialog.dart';
import 'shifts_strings.dart';

/// Who works when, one week at a time. Needs a [ShiftsCubit] above it.
class ShiftsScreen extends StatelessWidget {
  /// Creates the screen for the person [ownId].
  const ShiftsScreen({
    required this.ownId,
    required this.isAdmin,
    super.key,
    this.clock = DateTime.now,
    this.dayNote,
    this.footer,
  });

  /// Whose shifts stand out.
  final String ownId;

  /// Whether to offer changes.
  final bool isAdmin;

  /// Tells the time at the venue.
  final DateTime Function() clock;

  /// Builds what the app wants to show next to a day and its name.
  final Widget Function(DateTime day, String dayName)? dayNote;

  /// What the app wants to show below the week.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final strings = ShiftsStrings.of(context);
    final state = context.watch<ShiftsCubit>().state;
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                _header(context, strings, state),
                _weekBar(context, strings, state.monday),
                ...switch (state) {
                  ShiftsLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: strings.loading,
                        ),
                      ),
                    ),
                  ],
                  ShiftsFailure(:final error) => [
                    const SizedBox(height: 32),
                    Text(strings.explain(error), textAlign: .center),
                    const SizedBox(height: 16),
                    Center(
                      child: shiftControl(
                        'retry_button',
                        (key) => FilledButton(
                          key: key,
                          onPressed: context.read<ShiftsCubit>().load,
                          child: Text(strings.retry),
                        ),
                      ),
                    ),
                  ],
                  ShiftsReady(:final schedule) => [
                    for (var i = 0; i < 7; i++)
                      ..._day(
                        context,
                        strings,
                        schedule,
                        schedule.firstDay.add(Duration(days: i)),
                      ),
                    if (isAdmin && schedule.shifts.isNotEmpty)
                      ..._totals(context, strings, schedule),
                    ?footer,
                  ],
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(
    BuildContext context,
    ShiftsStrings strings,
    ShiftsState state,
  ) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 16,
    runSpacing: 8,
    children: [
      Semantics(
        header: true,
        child: Text(
          strings.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          shiftControl(
            'refresh_button',
            (key) => IconButton(
              key: key,
              tooltip: strings.refresh,
              icon: const Icon(Icons.refresh),
              onPressed: () => _refresh(context),
            ),
          ),
          if (isAdmin && state is ShiftsReady) ...[
            shiftControl(
              'types_button',
              (key) => OutlinedButton(
                key: key,
                onPressed: () => showShiftTypes(context),
                child: Text(strings.types),
              ),
            ),
            shiftControl(
              'add_button',
              (key) => FilledButton.icon(
                key: key,
                icon: const Icon(Icons.add),
                label: Text(strings.add),
                onPressed: () => _add(context, state.schedule, null),
              ),
            ),
          ],
        ],
      ),
    ],
  );

  Widget _weekBar(
    BuildContext context,
    ShiftsStrings strings,
    DateTime monday,
  ) {
    final cubit = context.read<ShiftsCubit>();
    final thisMonday = mondayOf(clock());
    Widget arrow(String id, String label, IconData icon, int days) =>
        shiftControl(
          id,
          (key) => IconButton(
            key: key,
            tooltip: label,
            icon: Icon(icon),
            onPressed: () => cubit.show(monday.add(Duration(days: days))),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          arrow('previous_button', strings.previous, Icons.chevron_left, -7),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                strings.week(monday),
                key: const ValueKey('tavern_shifts_week'),
                textAlign: .center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          if (monday != thisMonday)
            shiftControl(
              'this_week_button',
              (key) => TextButton(
                key: key,
                onPressed: () => cubit.show(thisMonday),
                child: Text(strings.thisWeek),
              ),
            ),
          arrow('next_button', strings.next, Icons.chevron_right, 7),
        ],
      ),
    );
  }

  List<Widget> _day(
    BuildContext context,
    ShiftsStrings strings,
    ScheduleDto schedule,
    DateTime day,
  ) {
    final theme = Theme.of(context);
    final now = clock();
    final isToday = day == DateTime.utc(now.year, now.month, now.day);
    final shifts = schedule.shifts.where((shift) => shift.day == day).toList();
    return [
      const Divider(height: 8),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              // On a phone, the note goes below the name.
              child: Wrap(
                alignment: .spaceBetween,
                crossAxisAlignment: .center,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      isToday
                          ? '${strings.dayName(day)} · ${strings.today}'
                          : strings.dayName(day),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: isToday ? theme.colorScheme.primary : null,
                        fontWeight: isToday ? .bold : null,
                      ),
                    ),
                  ),
                  ?dayNote?.call(day, strings.dayName(day)),
                ],
              ),
            ),
            if (isAdmin)
              shiftControl(
                'add_${day.weekday}',
                (key) => IconButton(
                  key: key,
                  tooltip: '${strings.add}: ${strings.dayName(day)}',
                  icon: const Icon(Icons.add),
                  onPressed: () => _add(context, schedule, day),
                ),
              ),
          ],
        ),
      ),
      if (shifts.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            strings.nobody,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      for (final shift in shifts) _row(context, strings, schedule, shift),
    ];
  }

  Widget _row(
    BuildContext context,
    ShiftsStrings strings,
    ScheduleDto schedule,
    ShiftDto shift,
  ) {
    final theme = Theme.of(context);
    final isOwn = shift.accountId == ownId;
    final color = isOwn ? theme.colorScheme.onPrimaryContainer : null;
    final person = strings.personName(
      schedule.person(shift.accountId),
      isOwn: isOwn,
    );
    return Card.filled(
      key: ValueKey('shift ${shift.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      color: isOwn ? theme.colorScheme.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Row(
                    spacing: 12,
                    children: [
                      Text(
                        strings.hours(shift.hours),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: color,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              person,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: color,
                              ),
                            ),
                            if (shift.name case final name?)
                              Text(
                                name,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: color,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isAdmin)
                changeMenu(
                  id: 'menu_${shift.id}',
                  strings: strings,
                  label: '$person, ${strings.hours(shift.hours)}',
                  color: color,
                  onEdit: () => _edit(context, schedule, shift),
                  onDelete: () => _delete(context, strings, person, shift),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _totals(
    BuildContext context,
    ShiftsStrings strings,
    ScheduleDto schedule,
  ) {
    final minutes = <String, int>{};
    for (final shift in schedule.shifts) {
      minutes.update(
        shift.accountId,
        (sum) => sum + shift.hours.length,
        ifAbsent: () => shift.hours.length,
      );
    }
    return [
      const Divider(height: 24),
      Semantics(
        header: true,
        child: Text(
          strings.hoursPerPerson,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      for (final person in schedule.people)
        if (minutes[person.accountId] case final total?)
          MergeSemantics(
            key: ValueKey('total ${person.accountId}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                spacing: 16,
                children: [
                  Expanded(child: Text(strings.personName(person))),
                  Text(strings.length(total)),
                ],
              ),
            ),
          ),
    ];
  }

  Future<void> _add(
    BuildContext context,
    ScheduleDto schedule,
    DateTime? day,
  ) async {
    final now = clock();
    final today = DateTime.utc(now.year, now.month, now.day);
    await editShift(
      context,
      schedule: schedule,
      // Today, if this is the week that is shown.
      day:
          day ??
          (mondayOf(today) == schedule.firstDay ? today : schedule.firstDay),
      shift: null,
    );
  }

  Future<void> _edit(
    BuildContext context,
    ScheduleDto schedule,
    ShiftDto shift,
  ) => editShift(context, schedule: schedule, day: shift.day, shift: shift);

  Future<void> _delete(
    BuildContext context,
    ShiftsStrings strings,
    String person,
    ShiftDto shift,
  ) async {
    if (await confirmDelete(
          context,
          text:
              '$person\n${strings.dayName(shift.day)}, '
              '${strings.hours(shift.hours)}',
        ) &&
        context.mounted) {
      await tellIfFailed(context, (shifts) => shifts.delete(shift.id));
    }
  }

  Future<void> _refresh(BuildContext context) async {
    final strings = ShiftsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (await context.read<ShiftsCubit>().refresh() case final error?) {
      sayShiftText(messenger, strings.explain(error));
    }
  }
}

extension on ScheduleDto {
  ShiftPersonDto? person(String id) =>
      people.where((person) => person.accountId == id).firstOrNull;
}
