import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../labels.dart';
import '../theme/leaf.dart';
import '../theme/realm_theme.dart';
import 'button.dart';
import 'dialog.dart';
import 'pressable.dart';

/// Asks for a day between [first] and [last], and returns it, or `null` if
/// people pick none.
Future<DateTime?> showRealmDatePicker({
  required BuildContext context,
  required DateTime first,
  required DateTime last,
  DateTime? initial,
}) => showRealmDialog(
  context: context,
  builder: (_) => _DatePicker(
    first: _dayOf(first),
    last: _dayOf(last),
    initial: _dayOf(initial ?? DateTime.now()),
  ),
);

DateTime _dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

class _DatePicker extends StatefulWidget {
  const _DatePicker({
    required this.first,
    required this.last,
    required this.initial,
  });

  final DateTime first;
  final DateTime last;
  final DateTime initial;

  @override
  State<_DatePicker> createState() => _DatePickerState();
}

class _DatePickerState extends State<_DatePicker> {
  late DateTime _day = switch (widget.initial) {
    final day when day.isBefore(widget.first) => widget.first,
    final day when day.isAfter(widget.last) => widget.last,
    final day => day,
  };
  late DateTime _month = DateTime(_day.year, _day.month);

  void _turn(int months) =>
      setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final labels = RealmLabels.of(context);
    final texts = context.texts;
    // Whole days, whatever the clocks do in between.
    final blanks = _month.weekday - DateTime.monday;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = [
      for (var i = 0; i < blanks; i++) const SizedBox(height: 48),
      for (var day = 1; day <= days; day++)
        _dayButton(DateTime(_month.year, _month.month, day), labels),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox(height: 48));
    }
    final next = DateTime(_month.year, _month.month + 1);
    return RealmDialog(
      key: const ValueKey('realm_date_picker'),
      maxWidth: 400,
      // Seven days side by side need the room on a small phone.
      edge: 8,
      title: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(labels.month(_month)),
            ),
          ),
          RealmIconButton(
            key: const ValueKey('realm_date_picker_previous'),
            icon: const Icon(RealmIcons.chevronLeft),
            tooltip: labels.previousMonth,
            onPressed: _month.isAfter(widget.first) ? () => _turn(-1) : null,
          ),
          RealmIconButton(
            key: const ValueKey('realm_date_picker_next'),
            icon: const Icon(RealmIcons.chevronRight),
            tooltip: labels.nextMonth,
            onPressed: next.isAfter(widget.last) ? null : () => _turn(1),
          ),
        ],
      ),
      content: Column(
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                for (final name in labels.weekdays.split(' '))
                  Expanded(
                    child: Text(
                      name,
                      style: texts.tiny,
                      textAlign: .center,
                      maxLines: 1,
                      textScaler: .noScaling,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (var row = 0; row < cells.length; row += 7)
            Row(
              children: [
                for (final cell in cells.sublist(row, row + 7))
                  Expanded(child: cell),
              ],
            ),
        ],
      ),
      actions: [
        RealmButton.quiet(
          onPressed: () => Navigator.pop(context),
          child: Text(labels.cancel),
        ),
        RealmButton(
          key: const ValueKey('realm_date_picker_choose'),
          onPressed: () => Navigator.pop(context, _day),
          child: Text(labels.choose),
        ),
      ],
    );
  }

  Widget _dayButton(DateTime day, RealmLabels labels) {
    final isPossible = !day.isBefore(widget.first) && !day.isAfter(widget.last);
    final isChosen = day == _day;
    final isToday = day == _dayOf(DateTime.now());
    return MergeSemantics(
      child: Semantics(
        label: '${day.day}. ${labels.month(day)}',
        child: RealmPressable.builder(
          key: ValueKey('realm_date_picker_${day.day}'),
          selected: isChosen,
          onPressed: isPossible ? () => setState(() => _day = day) : null,
          builder: (context, states) {
            final colors = context.colors;
            final color = switch (isPossible) {
              _ when isChosen => colors.onBrand,
              true => colors.ink,
              false => colors.lineStrong,
            };
            return SizedBox(
              height: 48,
              child: Center(
                child: PressTint(
                  states: states,
                  corners: Leaf.small,
                  color: color,
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: .center,
                    decoration: BoxDecoration(
                      color: isChosen ? colors.brand : null,
                      borderRadius: Leaf.small,
                      border: isToday && !isChosen
                          ? Border.all(color: colors.brand)
                          : null,
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        '${day.day}',
                        textScaler: .noScaling,
                        style: context.texts.label.copyWith(color: color),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
