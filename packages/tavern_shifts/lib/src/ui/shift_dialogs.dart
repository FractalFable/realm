import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/shifts_cubit.dart';
import 'shift_controls.dart';
import 'shifts_strings.dart';

/// Asks whether to delete what [text] describes.
Future<bool> confirmDelete(BuildContext context, {required String text}) async {
  final strings = ShiftsStrings.of(context);
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('tavern_shifts_confirm_dialog'),
      scrollable: true,
      title: Text('${strings.delete}?'),
      content: Text(text),
      actions: [
        _cancelButton(strings, () => Navigator.pop(context)),
        shiftControl(
          'confirm_button',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.delete),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

Widget _cancelButton(ShiftsStrings strings, VoidCallback? onPressed) =>
    shiftControl(
      'cancel_button',
      (key) => TextButton(
        key: key,
        onPressed: onPressed,
        child: Text(strings.cancel),
      ),
    );

/// Opens the form for [shift], or for a new one on [day].
///
/// Needs a [ShiftsCubit] above [context].
Future<void> editShift(
  BuildContext context, {
  required ScheduleDto schedule,
  required DateTime day,
  required ShiftDto? shift,
}) {
  final cubit = context.read<ShiftsCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _ShiftDialog(
      title: (strings) => shift == null ? strings.add : strings.edit,
      name: shift?.name,
      hours: shift?.hours,
      schedule: schedule,
      accountId: shift?.accountId,
      day: day,
      send: (accountId, day, name, hours) => cubit.change(
        (shifts) => shifts.save(
          .new(
            id: shift?.id,
            accountId: accountId!,
            day: day!,
            name: name,
            hours: hours,
          ),
        ),
      ),
    ),
  );
}

/// Opens the form for [type], or for a new one. Returns the server's last
/// answer, or `null` if nothing was sent.
///
/// Needs a [ShiftsCubit] above [context].
Future<ApiResult<void>?> editShiftType(
  BuildContext context,
  ShiftTypeDto? type,
) async {
  final cubit = context.read<ShiftsCubit>();
  ApiResult<void>? answer;
  await showDialog<void>(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _ShiftDialog(
      title: (strings) => type == null ? strings.addType : strings.edit,
      name: type?.name,
      hours: type?.hours,
      send: (_, _, name, hours) async => answer = await cubit.change(
        (shifts) =>
            shifts.saveType(.new(id: type?.id, name: name!, hours: hours)),
      ),
    ),
  );
  return answer;
}

/// The minutes from midnight to a typed time, such as `16:00`, `16.00`, `1600`
/// or `16`, or `null` if it is not one.
int? parseTypedTime(String text) {
  final match = _typedTime.firstMatch(text.trim());
  if (match == null) {
    return null;
  }
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

final _typedTime = RegExp(r'^(\d{1,2})(?:[:.]?(\d{2}))?$');

/// A form for a shift, or for a kind of shift if there is no [schedule].
class _ShiftDialog extends StatefulWidget {
  const _ShiftDialog({
    required this.title,
    required this.name,
    required this.hours,
    required this.send,
    this.schedule,
    this.accountId,
    this.day,
  });

  final String Function(ShiftsStrings strings) title;
  final String? name;
  final OpeningPeriod? hours;
  final ScheduleDto? schedule;
  final String? accountId;
  final DateTime? day;

  /// Gets a person and a day if there is a [schedule], or else a name.
  final Future<ApiResult<void>> Function(
    String? accountId,
    DateTime? day,
    String? name,
    OpeningPeriod hours,
  )
  send;

  @override
  State<_ShiftDialog> createState() => _ShiftDialogState();
}

class _ShiftDialogState extends State<_ShiftDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _starts = TextEditingController(text: widget.hours?.opens);
  late final _ends = TextEditingController(text: widget.hours?.closes);
  late String? _accountId = widget.accountId;
  late DateTime? _day = widget.day;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    _name.dispose();
    _starts.dispose();
    _ends.dispose();
    super.dispose();
  }

  /// What is typed, or `null` while a time is missing or wrong.
  OpeningPeriod? get _hours =>
      switch ((parseTypedTime(_starts.text), parseTypedTime(_ends.text))) {
        (final starts?, final ends?) => OpeningPeriod(
          opensAt: starts,
          closesAt: ends,
        ),
        _ => null,
      };

  Future<void> _save() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final name = _name.text.trim();
    final result = await widget.send(
      _accountId,
      _day,
      name.isEmpty ? null : name,
      _hours!,
    );
    if (!mounted) {
      return;
    }
    final isRefused = switch (result.errorOrNull?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    // Someone who is no longer an admin has nothing to save here.
    if (result.isOk || isRefused) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _error = result.errorOrNull;
    });
  }

  void _use(ShiftTypeDto type) => setState(() {
    _name.text = type.name;
    _starts.text = type.hours.opens;
    _ends.text = type.hours.closes;
  });

  @override
  Widget build(BuildContext context) {
    final strings = ShiftsStrings.of(context);
    final schedule = widget.schedule;
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_shifts_edit_dialog'),
        scrollable: true,
        title: Text(widget.title(strings)),
        content: SizedBox(
          width: 400,
          child: Form(
            key: _formKey,
            child: AbsorbPointer(
              absorbing: _isBusy,
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  if (schedule != null) ...[
                    _personField(strings, schedule),
                    _dayField(strings, schedule),
                    if (schedule.types.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final type in schedule.types)
                            shiftControl(
                              'use_${type.id}',
                              (key) => ActionChip(
                                key: key,
                                label: Text(type.name),
                                onPressed: () => _use(type),
                              ),
                            ),
                        ],
                      ),
                  ],
                  Row(
                    crossAxisAlignment: .start,
                    spacing: 16,
                    children: [
                      Expanded(
                        child: _timeField('starts', strings.starts, _starts),
                      ),
                      Expanded(child: _timeField('ends', strings.ends, _ends)),
                    ],
                  ),
                  if (_hours case final hours?)
                    Text(
                      [
                        strings.length(hours.length),
                        if (hours.closesAt <= hours.opensAt) strings.nextDay,
                      ].join(', '),
                      key: const ValueKey('tavern_shifts_length'),
                    ),
                  _nameField(strings, isOptional: schedule != null),
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.explain(error),
                        key: const ValueKey('tavern_shifts_error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          _cancelButton(strings, _isBusy ? null : () => Navigator.pop(context)),
          shiftControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }

  Widget _personField(ShiftsStrings strings, ScheduleDto schedule) =>
      shiftControl(
        'person_field',
        (key) => DropdownButtonFormField<String>(
          key: key,
          initialValue: _accountId,
          isExpanded: true,
          decoration: _decoration(strings.person),
          items: [
            for (final person in schedule.people)
              // Someone who left can still be on the shift that is open.
              if (person.isActive || person.accountId == widget.accountId)
                DropdownMenuItem(
                  value: person.accountId,
                  child: Semantics(
                    identifier: 'tavern_shifts_person_${person.accountId}',
                    child: Text(
                      strings.personName(person),
                      overflow: .ellipsis,
                    ),
                  ),
                ),
          ],
          onChanged: (id) => setState(() => _accountId = id),
          validator: (id) => id == null ? strings.noPerson : null,
        ),
      );

  Widget _dayField(ShiftsStrings strings, ScheduleDto schedule) => shiftControl(
    'day_field',
    (key) => DropdownButtonFormField<DateTime>(
      key: key,
      initialValue: _day,
      isExpanded: true,
      decoration: _decoration(strings.day),
      items: [
        for (var i = 0; i < 7; i++)
          if (schedule.firstDay.add(Duration(days: i)) case final day)
            DropdownMenuItem(value: day, child: Text(strings.dayName(day))),
      ],
      onChanged: (day) => setState(() => _day = day),
    ),
  );

  Widget _timeField(
    String id,
    String label,
    TextEditingController controller,
  ) => shiftControl(
    '${id}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      keyboardType: .datetime,
      decoration: _decoration(label),
      onChanged: (_) => setState(() {}), // Shows the length.
      onFieldSubmitted: (_) => _save(),
      validator: (text) => parseTypedTime(text ?? '') == null
          ? ShiftsStrings.of(context).invalidTime
          : null,
    ),
  );

  Widget _nameField(
    ShiftsStrings strings, {
    required bool isOptional,
  }) => shiftControl(
    'name_field',
    (key) => TextFormField(
      key: key,
      controller: _name,
      textCapitalization: .sentences,
      decoration: _decoration(isOptional ? strings.optionalName : strings.name),
      onFieldSubmitted: (_) => _save(),
      validator: (text) {
        final isEmpty = text == null || text.trim().isEmpty;
        return isEmpty && isOptional || normalizeShiftName(text ?? '') != null
            ? null
            : strings.invalidName;
      },
    ),
  );

  static InputDecoration _decoration(String label) => InputDecoration(
    border: const OutlineInputBorder(),
    labelText: label,
    errorMaxLines: 3,
  );
}
