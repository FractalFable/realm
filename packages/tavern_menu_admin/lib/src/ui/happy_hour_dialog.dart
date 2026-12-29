import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/happy_hours_cubit.dart';
import 'happy_hour_strings.dart';
import 'hours_fields.dart';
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
  late final _hours = HoursEditor(switch (_old) {
    null => null,
    final old => WeeklyHoursDto(days: old.days, hours: old.hours),
  });
  late final _percent = TextEditingController(
    text: switch (_old) {
      null => null,
      final old => '${old.percentOff}',
    },
  );

  /// Empty for the whole menu. Without those that are gone, or nobody could see
  /// why the form does not change.
  late final Set<String> _categoryIds = {
    for (final category in widget.menu.categories)
      if (_old?.categoryIds?.contains(category.id) ?? false) category.id,
  };
  late bool _isWholeMenu = _old == null || _old.categoryIds == null;

  @override
  void dispose() {
    _hours.dispose();
    _percent.dispose();
    super.dispose();
  }

  static int? _percentIn(String text) => switch (int.tryParse(text.trim())) {
    final percent? when isPercentOff(percent) => percent,
    _ => null,
  };

  Future<ApiResult<void>> _send() {
    final WeeklyHoursDto(:days, :hours) = _hours.value;
    return widget.send(
      HappyHourDto(
        id: _old?.id,
        days: days,
        hours: hours,
        percentOff: _percentIn(_percent.text)!,
        categoryIds: _isWholeMenu ? null : _categoryIds,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = HappyHourStrings.of(context);
    return SaveDialog(
      title: _old == null ? strings.add : strings.title,
      send: _send,
      explain: strings.explain,
      fields: [
        HoursFields(editor: _hours),
        MenuTextField(
          id: 'percent',
          label: strings.percentOff,
          controller: _percent,
          suffix: '%',
          keyboardType: .number,
          validator: (text) =>
              _percentIn(text) == null ? strings.invalidPercent : null,
        ),
        ChoiceChips(
          label: strings.what,
          // Its categories can all be gone.
          problem: () =>
              _isWholeMenu || _categoryIds.isNotEmpty ? null : strings.nothing,
          chips: [
            (
              id: 'whole_menu',
              text: strings.wholeMenu,
              isOn: _isWholeMenu,
              onChanged: ({required isOn}) => setState(() {
                _isWholeMenu = true;
                _categoryIds.clear();
              }),
            ),
            for (final category in widget.menu.categories)
              (
                id: 'category_${category.id}',
                text: category.name.resolve(strings.name),
                isOn: _categoryIds.contains(category.id),
                onChanged: ({required isOn}) => setState(() {
                  isOn
                      ? _categoryIds.add(category.id)
                      : _categoryIds.remove(category.id);
                  _isWholeMenu = _categoryIds.isEmpty;
                }),
              ),
          ],
        ),
      ],
    );
  }
}
