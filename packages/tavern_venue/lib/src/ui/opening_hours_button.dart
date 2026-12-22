import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/opening_hours_cubit.dart';
import 'venue_strings.dart';

/// Today's opening hours. Opens the whole week when tapped.
///
/// Needs an [OpeningHoursCubit] above it. Takes no space while the hours are
/// unknown, because guests can do without them.
class OpeningHoursButton extends StatefulWidget {
  /// Creates the button in the language [languageCode].
  const OpeningHoursButton({
    required this.languageCode,
    super.key,
    this.clock = DateTime.now,
  });

  /// Language of the texts, such as `sl`.
  final String languageCode;

  /// Tells the time, for guests at the venue.
  final DateTime Function() clock;

  @override
  State<OpeningHoursButton> createState() => _OpeningHoursButtonState();
}

class _OpeningHoursButtonState extends State<OpeningHoursButton> {
  late final Timer _everyMinute;

  @override
  void initState() {
    super.initState();
    // Guests leave the menu open, also past midnight and closing time.
    _everyMinute = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _everyMinute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<OpeningHoursCubit, OpeningHoursState>(
        builder: (context, state) => switch (state) {
          OpeningHoursReady(:final hours)
              when hours.weekly.isNotEmpty ||
                  _upcoming(hours, widget.clock()).isNotEmpty =>
            _button(context, hours),
          _ => const SizedBox.shrink(),
        },
      );

  Widget _button(BuildContext context, OpeningHoursDto hours) {
    final strings = VenueStrings.fromCode(widget.languageCode);
    return Semantics(
      identifier: 'tavern_venue_hours_button',
      child: TextButton.icon(
        key: const ValueKey('tavern_venue_hours_button'),
        icon: const Icon(Icons.schedule),
        label: Text(_label(hours, strings, widget.clock())),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _HoursDialog(
            hours: hours,
            strings: strings,
            languageCode: widget.languageCode,
            now: widget.clock(),
          ),
        ),
      ),
    );
  }
}

/// The period that began yesterday and is still running, if there is one.
OpeningPeriod? _sinceYesterday(OpeningHoursDto hours, DateTime now) {
  final minute = now.hour * 60 + now.minute;
  final yesterday = DateTime.utc(now.year, now.month, now.day - 1);
  return hours
      .periodsOn(yesterday)
      .where(
        (period) =>
            period.opensAt + period.length >
            OpeningPeriod.minutesPerDay + minute,
      )
      .firstOrNull;
}

String _label(OpeningHoursDto hours, VenueStrings strings, DateTime now) {
  if (_sinceYesterday(hours, now) case final period?) {
    return '${strings.openUntil} ${period.closes}';
  }
  if (hours.weekly.isEmpty && hours.specialDayOn(now) == null) {
    return strings.title; // Only special days are known, and today is not one.
  }
  final today = hours.periodsOn(now);
  return today.isEmpty
      ? strings.closedToday
      : '${strings.today} ${strings.periods(today)}';
}

/// Special days that are not over yet.
List<SpecialDayDto> _upcoming(OpeningHoursDto hours, DateTime now) {
  final first = DateTime.utc(
    now.year,
    now.month,
    now.day - (_sinceYesterday(hours, now) == null ? 0 : 1),
  );
  return [
    for (final day in hours.specialDays)
      if (!day.date.isBefore(first)) day,
  ];
}

class _HoursDialog extends StatelessWidget {
  const _HoursDialog({
    required this.hours,
    required this.strings,
    required this.languageCode,
    required this.now,
  });

  final OpeningHoursDto hours;
  final VenueStrings strings;
  final String languageCode;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final upcoming = _upcoming(hours, now);
    return AlertDialog(
      key: const ValueKey('tavern_venue_hours_dialog'),
      scrollable: true,
      title: Text(strings.title),
      content: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          if (hours.weekly.isNotEmpty)
            for (final day in Weekday.values)
              _HoursRow(
                label: strings.weekday(day),
                hours: strings.periods(hours.weekly[day] ?? const []),
                isToday: day == Weekday.of(now),
              ),
          if (upcoming.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Semantics(
                header: true,
                child: Text(
                  strings.specialDays,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          for (final day in upcoming)
            _HoursRow(
              label: strings.date(day.date),
              note: day.note?.resolve(languageCode),
              hours: strings.periods(day.periods),
              isToday: day.date == today,
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'tavern_venue_hours_close_button',
          child: TextButton(
            key: const ValueKey('tavern_venue_hours_close_button'),
            onPressed: () => Navigator.pop(context),
            child: Text(strings.done),
          ),
        ),
      ],
    );
  }
}

class _HoursRow extends StatelessWidget {
  const _HoursRow({
    required this.label,
    required this.hours,
    required this.isToday,
    this.note,
  });

  final String label;
  final String hours;
  final bool isToday;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.bodyMedium?.copyWith(
      fontWeight: isToday ? .bold : null,
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(label, style: style),
                  if (note case final note?)
                    Text(note, style: textTheme.bodySmall),
                ],
              ),
            ),
            Expanded(
              child: Text(hours, style: style, textAlign: .end),
            ),
          ],
        ),
      ),
    );
  }
}
