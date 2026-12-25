import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import 'hours_admin_strings.dart';
import 'hours_controls.dart';

/// The hours of a day, while someone edits them.
class PeriodEditors extends ChangeNotifier {
  /// Starts with [periods]. None means closed.
  PeriodEditors(List<OpeningPeriod> periods)
    : _rows = [for (final period in periods) _Row(period)];

  final List<_Row> _rows;

  /// The hours now. Only for a form that is valid.
  List<OpeningPeriod> get value => [for (final row in _rows) row.value!];

  void _add() {
    _rows.add(_Row(null));
    notifyListeners();
  }

  void _remove(_Row row) {
    _rows.remove(row);
    notifyListeners();
    // Its fields still use the controllers until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
  }

  void _clear() => _rows.toList().forEach(_remove);

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }
}

class _Row {
  _Row(OpeningPeriod? period)
    : opens = TextEditingController(text: period?.opens),
      closes = TextEditingController(text: period?.closes);

  final TextEditingController opens;
  final TextEditingController closes;

  /// What is typed, or `null` while a time is missing or wrong.
  OpeningPeriod? get value =>
      switch ((parseTypedTime(opens.text), parseTypedTime(closes.text))) {
        (final opens?, final closes?) => OpeningPeriod(
          opensAt: opens,
          closesAt: closes,
        ),
        _ => null,
      };

  void dispose() {
    opens.dispose();
    closes.dispose();
  }
}

/// Fields for the hours of a day, or a switch that says it is closed.
class PeriodsField extends StatelessWidget {
  /// Creates the fields for [periods].
  const PeriodsField({required this.periods, super.key});

  /// Holds what is typed.
  final PeriodEditors periods;

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    return ListenableBuilder(
      listenable: periods,
      builder: (context, _) => Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          hoursControl(
            'open_switch',
            (key) => SwitchListTile(
              key: key,
              contentPadding: EdgeInsets.zero,
              title: Text(strings.isOpen),
              value: periods._rows.isNotEmpty,
              onChanged: (isOpen) => isOpen ? periods._add() : periods._clear(),
            ),
          ),
          for (final (index, row) in periods._rows.indexed)
            _PeriodRow(
              key: ObjectKey(row),
              index: index,
              row: row,
              onRemove: periods._rows.length == 1
                  ? null
                  : () => periods._remove(row),
            ),
          if (periods._rows.isNotEmpty)
            Align(
              alignment: .centerStart,
              child: hoursControl(
                'add_period_button',
                (key) => TextButton.icon(
                  key: key,
                  icon: const Icon(Icons.add),
                  label: Text(strings.addPeriod),
                  onPressed: periods._add,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PeriodRow extends StatelessWidget {
  const _PeriodRow({
    required this.index,
    required this.row,
    required this.onRemove,
    super.key,
  });

  final int index;
  final _Row row;

  /// `null` for the only hours, which the switch removes.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    return Row(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Expanded(child: _time('opens', strings.opens, row.opens, strings)),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([row.opens, row.closes]),
            builder: (_, _) => _time(
              'closes',
              strings.closes,
              row.closes,
              strings,
              helper: switch (row.value) {
                final hours? when hours.closesAt <= hours.opensAt =>
                  strings.nextDay,
                _ => null,
              },
            ),
          ),
        ),
        if (onRemove case final onRemove?)
          hoursControl(
            'remove_period_$index',
            (key) => IconButton(
              key: key,
              tooltip: strings.removePeriod,
              icon: const Icon(Icons.close),
              onPressed: onRemove,
            ),
          ),
      ],
    );
  }

  Widget _time(
    String id,
    String label,
    TextEditingController controller,
    HoursAdminStrings strings, {
    String? helper,
  }) => hoursControl(
    '${id}_${index}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      keyboardType: .datetime,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        helperText: helper,
        helperMaxLines: 2,
        errorMaxLines: 2,
      ),
      validator: (text) =>
          parseTypedTime(text ?? '') == null ? strings.invalidTime : null,
    ),
  );
}
