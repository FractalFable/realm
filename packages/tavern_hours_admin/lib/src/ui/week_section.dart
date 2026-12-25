import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/hours_admin_cubit.dart';
import 'hours_admin_strings.dart';
import 'hours_controls.dart';
import 'periods_field.dart';

/// The hours of a normal week. A tap on a day changes them.
class WeekSection extends StatelessWidget {
  /// Creates the section for [hours]. It needs a [HoursAdminCubit] above it.
  const WeekSection({required this.hours, super.key});

  /// What the server knows.
  final OpeningHoursDto hours;

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    final isUnknown = hours.weekly.isEmpty;
    return Card.outlined(
      clipBehavior: .antiAlias,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (isUnknown)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(strings.noWeek),
            ),
          for (final day in Weekday.values)
            hoursControl(
              'day_${day.name}',
              (key) => ListTile(
                key: key,
                title: Text(strings.weekday(day)),
                // Without any hours, no day counts as closed.
                subtitle: isUnknown
                    ? null
                    : Text(strings.periods(hours.weekly[day] ?? const [])),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => unawaited(_edit(context, day)),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, Weekday day) {
    final cubit = context.read<HoursAdminCubit>();
    return showDialog(
      context: context,
      barrierDismissible: false, // A stray tap would lose what is typed.
      builder: (_) => _WeekdayForm(
        day: day,
        periods: hours.weekly[day] ?? const [],
        // Somebody else can change another day while the form is open.
        weekly: () => switch (cubit.state) {
          HoursAdminReady(:final hours) => hours.weekly,
          _ => null,
        },
        send: (weekly) => cubit.saveWeek(.new(weekly)),
      ),
    );
  }
}

class _WeekdayForm extends StatefulWidget {
  const _WeekdayForm({
    required this.day,
    required this.periods,
    required this.weekly,
    required this.send,
  });

  final Weekday day;

  /// The hours of [day] so far.
  final List<OpeningPeriod> periods;

  /// The week as it is now, or `null` while nobody knows.
  final Map<Weekday, List<OpeningPeriod>>? Function() weekly;
  final Future<ApiResult<void>> Function(
    Map<Weekday, List<OpeningPeriod>> weekly,
  )
  send;

  @override
  State<_WeekdayForm> createState() => _WeekdayFormState();
}

class _WeekdayFormState extends State<_WeekdayForm> {
  late final _periods = PeriodEditors(widget.periods);
  late final Set<Weekday> _days = {widget.day};

  @override
  void dispose() {
    _periods.dispose();
    super.dispose();
  }

  Map<Weekday, List<OpeningPeriod>>? get _weekly => switch (widget.weekly()) {
    null => null,
    final weekly => {...weekly, for (final day in _days) day: _periods.value},
  };

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    return HoursDialog(
      title: strings.weekday(widget.day),
      check: () {
        final weekly = _weekly;
        if (weekly == null) {
          return strings.unreachable; // The other days would get lost.
        }
        final overlaps = OpeningPeriod.overlap([
          for (final MapEntry(key: day, value: periods) in weekly.entries)
            for (final period in periods) (day.index, period),
        ], cycleDays: 7);
        return overlaps ? strings.overlap : null;
      },
      send: () => widget.send(_weekly!),
      fields: [
        PeriodsField(periods: _periods),
        Text(strings.sameHours),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final day in Weekday.values)
              if (day != widget.day)
                hoursControl(
                  'also_${day.name}',
                  (key) => FilterChip(
                    key: key,
                    label: Text(strings.weekday(day)),
                    selected: _days.contains(day),
                    onSelected: (isSelected) => setState(
                      () => isSelected ? _days.add(day) : _days.remove(day),
                    ),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}
