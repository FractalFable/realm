import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/happy_hours_cubit.dart';
import 'happy_hour_strings.dart';
import 'menu_dialogs.dart';

/// Opens the form for [happyHour], or for a new one. Needs a [HappyHoursCubit]
/// above [context].
Future<void> editHappyHour(
  BuildContext context, {
  required MenuDto menu,
  HappyHourDto? happyHour,
}) {
  final cubit = context.read<HappyHoursCubit>();
  return showRealmDialog(
    context: context,
    canDismiss: false, // A stray tap would lose what is typed.
    builder: (_) =>
        _HappyHourDialog(menu: menu, happyHour: happyHour, send: cubit.save),
  );
}

class _HappyHourDialog extends StatefulWidget {
  const _HappyHourDialog({
    required this.menu,
    required this.happyHour,
    required this.send,
  });

  final MenuDto menu;
  final HappyHourDto? happyHour;
  final Future<ApiResult<void>> Function(HappyHourDto happyHour) send;

  @override
  State<_HappyHourDialog> createState() => _HappyHourDialogState();
}

class _HappyHourDialogState extends State<_HappyHourDialog> {
  late final HappyHourDto? _old = widget.happyHour;
  late final _starts = TextEditingController(text: _old?.hours.opens);
  late final _ends = TextEditingController(text: _old?.hours.closes);
  late final _percent = TextEditingController(
    text: switch (_old) {
      null => null,
      final old => '${old.percentOff}',
    },
  );
  late final Set<Weekday> _days = {...?_old?.days};

  /// Empty for the whole menu. Without those that are gone, or nobody could see
  /// why the form does not change.
  late final Set<String> _categoryIds = {
    for (final category in widget.menu.categories)
      if (_old?.categoryIds?.contains(category.id) ?? false) category.id,
  };
  late bool _isWholeMenu = _old == null || _old.categoryIds == null;

  @override
  void dispose() {
    _starts.dispose();
    _ends.dispose();
    _percent.dispose();
    super.dispose();
  }

  static int? _percentIn(String text) => switch (int.tryParse(text.trim())) {
    final percent? when isPercentOff(percent) => percent,
    _ => null,
  };

  Future<ApiResult<void>> _send() => widget.send(
    HappyHourDto(
      id: _old?.id,
      days: _days,
      hours: OpeningPeriod(
        opensAt: parseTypedTime(_starts.text)!,
        closesAt: parseTypedTime(_ends.text)!,
      ),
      percentOff: _percentIn(_percent.text)!,
      categoryIds: _isWholeMenu ? null : _categoryIds,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = HappyHourStrings.of(context);
    final (starts, ends) = (
      parseTypedTime(_starts.text),
      parseTypedTime(_ends.text),
    );
    return SaveDialog(
      title: _old == null ? strings.add : strings.title,
      send: _send,
      explain: strings.explain,
      fields: [
        _chips(
          strings.onDays,
          problem: () => _days.isEmpty ? strings.noDays : null,
          chips: [
            for (final day in Weekday.values)
              (
                id: 'day_${day.name}',
                text: strings.days[day.index],
                isOn: _days.contains(day),
                onChanged: ({required isOn}) =>
                    isOn ? _days.add(day) : _days.remove(day),
              ),
          ],
        ),
        Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            for (final (id, label, controller) in [
              ('starts', strings.starts, _starts),
              ('ends', strings.ends, _ends),
            ])
              Expanded(
                child: MenuTextField(
                  id: id,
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
        MenuTextField(
          id: 'percent',
          label: strings.percentOff,
          controller: _percent,
          suffix: '%',
          keyboardType: .number,
          validator: (text) =>
              _percentIn(text) == null ? strings.invalidPercent : null,
        ),
        _chips(
          strings.what,
          // Its categories can all be gone.
          problem: () =>
              _isWholeMenu || _categoryIds.isNotEmpty ? null : strings.nothing,
          chips: [
            (
              id: 'whole_menu',
              text: strings.wholeMenu,
              isOn: _isWholeMenu,
              onChanged: ({required isOn}) {
                _isWholeMenu = true;
                _categoryIds.clear();
              },
            ),
            for (final category in widget.menu.categories)
              (
                id: 'category_${category.id}',
                text: category.name.resolve(strings.name),
                isOn: _categoryIds.contains(category.id),
                onChanged: ({required isOn}) {
                  isOn
                      ? _categoryIds.add(category.id)
                      : _categoryIds.remove(category.id);
                  _isWholeMenu = _categoryIds.isEmpty;
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _chips(
    String label, {
    required List<
      ({
        String id,
        String text,
        bool isOn,
        void Function({required bool isOn}) onChanged,
      })
    >
    chips,
    required String? Function() problem,
  }) => FormField<void>(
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
                  onSelected: (isOn) => setState(() => onChanged(isOn: isOn)),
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
