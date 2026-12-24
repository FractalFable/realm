import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/shifts_cubit.dart';
import 'shift_controls.dart';
import 'shifts_strings.dart';

/// Who works when, one week at a time. Needs a [ShiftsCubit] above it.
class ShiftsScreen extends StatelessWidget {
  /// Creates the screen for the person [ownId].
  const ShiftsScreen({
    required this.ownId,
    super.key,
    this.clock = DateTime.now,
  });

  /// Whose shifts stand out.
  final String ownId;

  /// Tells the time at the venue.
  final DateTime Function() clock;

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
                _header(context, strings),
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
                  ],
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, ShiftsStrings strings) => Wrap(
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
              child: Semantics(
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
            ],
          ),
        ),
      ),
    );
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
