import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/checklists_cubit.dart';
import 'checklist_controls.dart';
import 'checklists_strings.dart';

/// Opens the form for [checklist], or for a new one. Needs a [ChecklistsCubit]
/// above [context].
Future<void> editChecklist(BuildContext context, [ChecklistDto? checklist]) {
  final cubit = context.read<ChecklistsCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _ChecklistForm(checklist: checklist, send: cubit.save),
  );
}

/// It stays open until the server has saved it, so that a lost connection loses
/// nobody's typing.
class _ChecklistForm extends StatefulWidget {
  const _ChecklistForm({required this.checklist, required this.send});

  final ChecklistDto? checklist;
  final Future<ApiResult<void>> Function(SaveChecklistRequest request) send;

  @override
  State<_ChecklistForm> createState() => _ChecklistFormState();
}

class _ChecklistFormState extends State<_ChecklistForm> {
  static const _intervals = [30, 60, 90, 120, 180, 240, 360, 480];

  final _formKey = GlobalKey<FormState>();
  late final _old = widget.checklist?.schedule;
  late final _name = TextEditingController(text: widget.checklist?.name);
  late final _tasks = TextEditingController(
    text: widget.checklist?.tasks.join('\n'),
  );
  late final _starts = TextEditingController(text: _old?.hours.opens);
  late final _ends = TextEditingController(text: _old?.hours.closes);
  late final Set<Weekday> _days = {...(_old?.days ?? Weekday.values)};
  late int? _every = _old?.everyMinutes;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    for (final controller in [_name, _tasks, _starts, _ends]) {
      controller.dispose();
    }
    super.dispose();
  }

  static List<String>? _tasksIn(String text) =>
      normalizeChecklistTasks(const LineSplitter().convert(text));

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
    final result = await widget.send(
      SaveChecklistRequest(
        id: widget.checklist?.id,
        name: normalizeChecklistName(_name.text)!,
        tasks: _tasksIn(_tasks.text)!,
        schedule: ChecklistSchedule(
          days: _days,
          hours: _hours!,
          everyMinutes: _every,
        ),
      ),
    );
    if (!mounted) {
      return;
    }
    // Someone who is no longer an admin has nothing to do here either.
    if (result.isOk || isRefusal(result.errorOrNull)) {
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

  @override
  Widget build(BuildContext context) {
    final strings = ChecklistsStrings.of(context);
    final hours = _hours;
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_checklists_edit_dialog'),
        scrollable: true,
        title: Text(widget.checklist == null ? strings.add : strings.edit),
        content: SizedBox(
          width: 560,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(
                absorbing: _isBusy,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    _textField(
                      'name',
                      _name,
                      label: strings.name,
                      check: (text) => normalizeChecklistName(text) == null
                          ? strings.invalidName
                          : null,
                    ),
                    _textField(
                      'tasks',
                      _tasks,
                      label: strings.tasks,
                      hint: strings.tasksHint,
                      isLong: true,
                      check: (text) =>
                          _tasksIn(text) == null ? strings.invalidTasks : null,
                    ),
                    _daysField(strings),
                    Row(
                      crossAxisAlignment: .start,
                      spacing: 16,
                      children: [
                        for (final (id, label, controller) in [
                          ('starts', strings.starts, _starts),
                          ('ends', strings.ends, _ends),
                        ])
                          Expanded(
                            child: _textField(
                              id,
                              controller,
                              label: label,
                              check: (text) => parseTypedTime(text) == null
                                  ? strings.invalidTime
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    if (hours != null && hours.closesAt <= hours.opensAt)
                      Text(strings.nextDay),
                    _repeatField(strings),
                    if (error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          strings.explain(error),
                          key: const ValueKey('tavern_checklists_error'),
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
        ),
        actions: [
          checklistControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          checklistControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.saving : strings.save),
            ),
          ),
        ],
      ),
    );
  }

  Widget _daysField(ChecklistsStrings strings) => FormField<void>(
    validator: (_) => _days.isEmpty ? strings.noDays : null,
    builder: (field) => InputDecorator(
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: strings.onDays,
        errorText: field.errorText,
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final day in Weekday.values)
            checklistControl(
              'day_${day.name}',
              (key) => FilterChip(
                key: key,
                label: Text(strings.days[day.index]),
                selected: _days.contains(day),
                onSelected: (isOn) =>
                    setState(() => isOn ? _days.add(day) : _days.remove(day)),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _repeatField(ChecklistsStrings strings) => checklistControl(
    'repeat_field',
    (key) => DropdownButtonFormField<int?>(
      key: key,
      initialValue: _every,
      isExpanded: true,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: strings.repeat,
        errorMaxLines: 3,
      ),
      items: [
        for (final minutes in {null, ..._intervals, _old?.everyMinutes})
          DropdownMenuItem(value: minutes, child: Text(strings.every(minutes))),
      ],
      onChanged: (minutes) => _every = minutes,
      validator: (minutes) {
        final length = _hours?.length;
        return minutes != null && length != null && minutes >= length
            ? strings.invalidRepeat
            : null;
      },
    ),
  );

  Widget _textField(
    String id,
    TextEditingController controller, {
    required String label,
    required String? Function(String text) check,
    String? hint,
    bool isLong = false,
  }) => checklistControl(
    '${id}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      minLines: isLong ? 4 : 1,
      maxLines: isLong ? 12 : 1,
      keyboardType: isLong ? .multiline : null,
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        helperText: hint,
        helperMaxLines: 2,
        errorMaxLines: 3,
        alignLabelWithHint: true,
      ),
      onChanged: (_) => setState(() {}), // Shows whether it ends the next day.
      validator: (text) => check(text ?? ''),
    ),
  );
}
