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

/// Special days in a row with the same hours and the same note, such as a long
/// holiday. People see and change them together.
typedef SpecialDays = List<SpecialDayDto>;

/// Groups the days from [today] on.
List<SpecialDays> groupSpecialDays(
  List<SpecialDayDto> days, {
  required DateTime today,
}) {
  final groups = <SpecialDays>[];
  for (final day in days.where((day) => !day.date.isBefore(today))) {
    final last = groups.lastOrNull?.last;
    if (last != null &&
        groups.last.length < maxSpecialDaysAtOnce &&
        day == last.copyWith(date: last.date.add(const Duration(days: 1)))) {
      groups.last.add(day);
    } else {
      groups.add([day]);
    }
  }
  return groups;
}

/// The coming days with other hours, to add, change and delete.
class SpecialDaysSection extends StatelessWidget {
  /// Creates the section for [hours]. It needs a [HoursAdminCubit] above it.
  const SpecialDaysSection({
    required this.hours,
    required this.today,
    super.key,
  });

  /// What the server knows.
  final OpeningHoursDto hours;

  /// The date today, as midnight UTC.
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    final groups = groupSpecialDays(hours.specialDays, today: today);
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(strings.specialHint),
        if (groups.isEmpty)
          Text(strings.noSpecialDays)
        else
          Card.outlined(
            clipBehavior: .antiAlias,
            child: Column(
              children: [
                for (final days in groups) _row(context, strings, days),
              ],
            ),
          ),
        hoursControl(
          'add_button',
          (key) => FilledButton.tonalIcon(
            key: key,
            icon: const Icon(Icons.add),
            label: Text(strings.addSpecialDay),
            onPressed: () => unawaited(_edit(context, const [])),
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    HoursAdminStrings strings,
    SpecialDays days,
  ) {
    final SpecialDayDto(:date, :periods, :note) = days.first;
    final id = date.toIso8601String().substring(0, 10);
    final when = strings.days(date, days.last.date);
    return hoursControl(
      'special_$id',
      (key) => ListTile(
        key: key,
        title: Text(when),
        subtitle: Text(
          [strings.periods(periods), ?note?.resolve(strings.name)].join('\n'),
        ),
        onTap: () => unawaited(_edit(context, days)),
        trailing: hoursControl(
          'delete_$id',
          (key) => IconButton(
            key: key,
            tooltip: '${strings.delete}: $when',
            icon: const Icon(Icons.delete_outlined),
            onPressed: () => unawaited(_delete(context, days, when)),
          ),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, SpecialDays days) {
    final cubit = context.read<HoursAdminCubit>();
    return showDialog(
      context: context,
      barrierDismissible: false, // A stray tap would lose what is typed.
      builder: (_) => _SpecialDaysForm(
        days: days,
        today: today,
        send: cubit.changeSpecialDays,
      ),
    );
  }

  Future<void> _delete(BuildContext context, SpecialDays days, String when) {
    final cubit = context.read<HoursAdminCubit>();
    return showDialog(
      context: context,
      builder: (context) {
        final strings = HoursAdminStrings.of(context);
        return HoursDialog(
          title: '${strings.delete}: $when',
          saveLabel: strings.delete,
          fields: [Text(strings.deleteText)],
          check: () => null,
          send: () => cubit.changeSpecialDays(
            .new(remove: [for (final day in days) day.date]),
          ),
        );
      },
    );
  }
}

class _SpecialDaysForm extends StatefulWidget {
  const _SpecialDaysForm({
    required this.days,
    required this.today,
    required this.send,
  });

  /// What to change. Empty for new ones.
  final SpecialDays days;
  final DateTime today;
  final Future<ApiResult<void>> Function(ChangeSpecialDaysRequest request) send;

  @override
  State<_SpecialDaysForm> createState() => _SpecialDaysFormState();
}

class _SpecialDaysFormState extends State<_SpecialDaysForm> {
  late DateTime _first = widget.days.firstOrNull?.date ?? widget.today;
  late DateTime _last = widget.days.lastOrNull?.date ?? widget.today;
  late final _periods = PeriodEditors(
    widget.days.firstOrNull?.periods ?? const [],
  );
  late final Map<String, String> _otherNotes = {
    ...?widget.days.firstOrNull?.note?.translations,
  }..removeWhere((language, _) => _notes.containsKey(language));
  late final Map<String, TextEditingController> _notes = {
    for (final language in ['en', 'sl'])
      language: TextEditingController(
        text: widget.days.firstOrNull?.note?.translations[language],
      ),
  };

  @override
  void dispose() {
    _periods.dispose();
    for (final note in _notes.values) {
      note.dispose();
    }
    super.dispose();
  }

  int get _length => _last.difference(_first).inDays + 1;

  LocalizedText? get _note {
    final texts = {
      ..._otherNotes,
      for (final MapEntry(key: language, value: note) in _notes.entries)
        if (note.text.trim() case final text when text.isNotEmpty)
          language: text,
    };
    return texts.isEmpty ? null : LocalizedText(texts);
  }

  Future<void> _pick({required bool isFirst}) async {
    final earliest = isFirst ? widget.today : _first;
    final now = isFirst ? _first : _last;
    // A file can have days that are further away.
    final latest = DateTime.utc(widget.today.year + 5, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: earliest,
      lastDate: now.isAfter(latest) ? now : latest,
    );
    if (picked == null || !mounted) {
      return;
    }
    final day = DateTime.utc(picked.year, picked.month, picked.day);
    setState(() {
      if (isFirst) {
        // A holiday that moves stays as long as it was.
        _last = day.add(Duration(days: _length - 1));
        _first = day;
      } else {
        _last = day;
      }
    });
  }

  String? _check(HoursAdminStrings strings) {
    if (_length > maxSpecialDaysAtOnce) {
      return strings.tooManyDays;
    }
    final periods = _periods.value;
    final overlaps = OpeningPeriod.overlap([
      for (var i = 0; i < _length; i++)
        for (final period in periods) (i, period),
    ]);
    return overlaps ? strings.overlap : null;
  }

  Future<ApiResult<void>> _send() => widget.send(
    .new(
      remove: [for (final day in widget.days) day.date],
      add: [
        for (var i = 0; i < _length; i++)
          SpecialDayDto(
            date: _first.add(Duration(days: i)),
            periods: _periods.value,
            note: _note,
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    return HoursDialog(
      title: widget.days.isEmpty
          ? strings.addSpecialDay
          : strings.editSpecialDay,
      check: () => _check(strings),
      send: _send,
      fields: [
        for (final (id, label, day, isFirst) in [
          ('first_day', strings.firstDay, _first, true),
          ('last_day', strings.lastDay, _last, false),
        ])
          hoursControl(
            '${id}_button',
            (key) => OutlinedButton.icon(
              key: key,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('$label: ${strings.date(day)}'),
              onPressed: () => unawaited(_pick(isFirst: isFirst)),
            ),
          ),
        PeriodsField(periods: _periods),
        for (final MapEntry(key: language, value: note) in _notes.entries)
          hoursControl(
            'note_${language}_field',
            (key) => TextFormField(
              key: key,
              controller: note,
              textCapitalization: .sentences,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: language == 'en' ? strings.noteEn : strings.noteSl,
                errorMaxLines: 3,
              ),
              validator: (text) =>
                  text == null ||
                      text.trim().isEmpty ||
                      isMenuName(LocalizedText({language: text}))
                  ? null
                  : strings.invalidNote,
            ),
          ),
      ],
    );
  }
}
