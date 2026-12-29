import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'happy_hour_strings.dart';
import 'menu_dialogs.dart';

/// Hours on some days of the week while somebody enters them.
class HoursEditor {
  /// Starts with [hours], or with nothing.
  HoursEditor([WeeklyHoursDto? hours])
    : days = {...?hours?.days},
      starts = TextEditingController(text: hours?.hours.opens),
      ends = TextEditingController(text: hours?.hours.closes);

  /// The days on which they start.
  final Set<Weekday> days;

  /// When they start, as typed.
  final TextEditingController starts;

  /// When they end, as typed.
  final TextEditingController ends;

  /// What is entered. The form has to be valid.
  WeeklyHoursDto get value => WeeklyHoursDto(
    days: days,
    hours: OpeningPeriod(
      opensAt: parseTypedTime(starts.text)!,
      closesAt: parseTypedTime(ends.text)!,
    ),
  );

  /// Releases the controllers.
  void dispose() {
    starts.dispose();
    ends.dispose();
  }
}

/// The fields for a [HoursEditor].
class HoursFields extends StatefulWidget {
  /// Creates the fields. A form with more than one tells them apart by [prefix].
  const HoursFields({required this.editor, this.prefix = '', super.key});

  /// What they change.
  final HoursEditor editor;

  /// Starts the end of every key and identifier.
  final String prefix;

  @override
  State<HoursFields> createState() => _HoursFieldsState();
}

class _HoursFieldsState extends State<HoursFields> {
  @override
  Widget build(BuildContext context) {
    final strings = HappyHourStrings.of(context);
    final HoursFields(:editor, :prefix) = widget;
    final (starts, ends) = (
      parseTypedTime(editor.starts.text),
      parseTypedTime(editor.ends.text),
    );
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        ChoiceChips(
          label: strings.onDays,
          problem: () => editor.days.isEmpty ? strings.noDays : null,
          chips: [
            for (final day in Weekday.values)
              (
                id: '${prefix}day_${day.name}',
                text: strings.days[day.index],
                isOn: editor.days.contains(day),
                onChanged: ({required isOn}) => setState(
                  () => isOn ? editor.days.add(day) : editor.days.remove(day),
                ),
              ),
          ],
        ),
        Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            for (final (id, label, controller) in [
              ('starts', strings.starts, editor.starts),
              ('ends', strings.ends, editor.ends),
            ])
              Expanded(
                child: MenuTextField(
                  id: '$prefix$id',
                  label: label,
                  controller: controller,
                  // Shows whether it ends the next day.
                  onChanged: () => setState(() {}),
                  validator: (text) =>
                      parseTypedTime(text) == null ? strings.invalidTime : null,
                ),
              ),
          ],
        ),
        if (starts != null && ends != null && ends <= starts)
          Text(strings.nextDay),
      ],
    );
  }
}

/// Chips of which any number can be on, with a label and what is wrong.
class ChoiceChips extends StatelessWidget {
  /// Creates the chips. Whoever hears of a change has to build them again.
  const ChoiceChips({
    required this.label,
    required this.chips,
    required this.problem,
    super.key,
  });

  /// What they are about.
  final String label;

  /// Each one, with the end of its key and identifier.
  final List<
    ({
      String id,
      String text,
      bool isOn,
      void Function({required bool isOn}) onChanged,
    })
  >
  chips;

  /// Says what is wrong when the form is saved, if anything.
  final String? Function() problem;

  @override
  Widget build(BuildContext context) => FormField<void>(
    validator: (_) => problem(),
    builder: (field) => Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Text(label, style: context.texts.name),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (:id, :text, :isOn, :onChanged) in chips)
              Semantics(
                identifier: 'tavern_menu_admin_$id',
                child: RealmChip(
                  key: ValueKey('tavern_menu_admin_$id'),
                  selected: isOn,
                  onSelected: (isOn) => onChanged(isOn: isOn),
                  child: Text(text),
                ),
              ),
          ],
        ),
        if (field.errorText case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: TextStyle(color: context.colors.danger)),
          ),
      ],
    ),
  );
}
