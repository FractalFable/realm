import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

import '../cubit/menu_admin_cubit.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';

/// Opens the form for [group], or for a new group of options.
///
/// Needs a [MenuAdminCubit] above [context].
Future<void> editOptionGroup(
  BuildContext context, {
  required MenuDto menu,
  OptionGroupDto? group,
}) {
  final cubit = context.read<MenuAdminCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _GroupDialog(
      menu: menu,
      group: group,
      send: (request) => cubit.change((menu) => menu.saveOptionGroup(request)),
    ),
  );
}

/// One option, while someone edits it.
class _OptionEditors(final MenuOptionDto? option, String price) {
  final TextEditors name = TextEditors(option?.name);
  final TextEditingController price = TextEditingController(text: price);
  final Set<Allergen> allergens = {...?option?.allergens};

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({
    required this.menu,
    required this.group,
    required this.send,
  });

  final MenuDto menu;
  final OptionGroupDto? group;
  final Future<ApiResult<void>> Function(SaveOptionGroupRequest request) send;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final _languages = menuLanguages(widget.menu);
  late final _name = TextEditors(widget.group?.name);
  late final _currency = CurrencyEditor(widget.menu.currencyCode);
  late int _min = widget.group?.min ?? 1;
  late int _max = widget.group?.max ?? 1;

  // Removed ones too, because their fields are still there for a frame.
  final List<_OptionEditors> _all = [];
  late final List<_OptionEditors> _options;
  bool _isFilled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isFilled) {
      return;
    }
    _isFilled = true;
    final strings = MenuAdminStrings.of(context);
    _options = [
      for (final option in widget.group?.options ?? const <MenuOptionDto>[])
        _editors(option, strings.typedPrice(option.price)),
      if (widget.group == null) ...[_editors(), _editors()],
    ];
  }

  _OptionEditors _editors([MenuOptionDto? option, String price = '0']) {
    final editors = _OptionEditors(option, price);
    _all.add(editors);
    return editors;
  }

  @override
  void dispose() {
    _name.dispose();
    _currency.dispose();
    for (final option in _all) {
      option.dispose();
    }
    super.dispose();
  }

  void _remove(_OptionEditors option) => setState(() {
    _options.remove(option);
    _max = _max.clamp(1, _options.length);
    _min = _min.clamp(0, _max);
  });

  void _moveUp(int index) =>
      setState(() => _options.insert(index - 1, _options.removeAt(index)));

  Future<ApiResult<void>> _send() => widget.send(
    .new(
      id: widget.group?.id,
      name: _name.value!,
      min: _min,
      max: _max,
      options: [
        for (final option in _options)
          .new(
            id: option.option?.id,
            name: option.name.value!,
            price: _currency.parse(option.price.text)!,
            allergens: option.allergens,
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    return SaveDialog(
      title: widget.group == null ? strings.addGroup : strings.editGroup,
      send: _send,
      fields: [
        ...nameFields(strings, _name, languages: _languages),
        MoreLanguages(
          prefix: 'tavern_menu_admin',
          shown: _languages,
          onAdd: (language) => setState(() => _languages.add(language)),
        ),
        _count(
          id: 'min',
          label: strings.atLeast,
          value: _min,
          first: 0,
          onChanged: (value) => _min = value,
        ),
        _count(
          id: 'max',
          label: strings.atMost,
          value: _max,
          first: 1,
          onChanged: (value) => _max = value,
          validator: (value) =>
              (value ?? 1) < _min ? strings.invalidRange : null,
        ),
        ..._currency.field(strings),
        for (final (index, option) in _options.indexed)
          _option(strings, index, option),
        if (_options.length < maxOptionsPerGroup)
          Semantics(
            identifier: 'tavern_menu_admin_add_option_button',
            child: OutlinedButton.icon(
              key: const ValueKey('tavern_menu_admin_add_option_button'),
              icon: const Icon(Icons.add),
              label: Text(strings.addOption),
              onPressed: () => setState(() => _options.add(_editors())),
            ),
          ),
        Text(strings.taxHint, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _count({
    required String id,
    required String label,
    required int value,
    required int first,
    required ValueChanged<int> onChanged,
    String? Function(int? value)? validator,
  }) => Semantics(
    // Starts over when the number of options changes what it can offer.
    key: ValueKey('$id of ${_options.length}'),
    identifier: 'tavern_menu_admin_${id}_field',
    child: DropdownButtonFormField<int>(
      key: ValueKey('tavern_menu_admin_${id}_field'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        errorMaxLines: 3,
      ),
      items: [
        for (var count = first; count <= _options.length; count++)
          DropdownMenuItem(
            value: count,
            child: Semantics(
              identifier: 'tavern_menu_admin_${id}_$count',
              child: Text('$count'),
            ),
          ),
      ],
      onChanged: (count) => onChanged(count ?? value),
      validator: validator,
    ),
  );

  Widget _option(MenuAdminStrings strings, int index, _OptionEditors option) {
    final title = '${strings.option} ${index + 1}';
    return Card.outlined(
      key: ObjectKey(option),
      margin: .zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (index > 0)
                  _button(
                    id: 'option_${index}_up_button',
                    tooltip: '${strings.moveUp}: $title',
                    icon: Icons.arrow_upward,
                    onPressed: () => _moveUp(index),
                  ),
                if (_options.length > 1)
                  _button(
                    id: 'option_${index}_remove_button',
                    tooltip: '${strings.removeOption}: $title',
                    icon: Icons.delete_outlined,
                    onPressed: () => _remove(option),
                  ),
              ],
            ),
            ...nameFields(
              strings,
              option.name,
              languages: _languages,
              prefix: 'option_${index}_',
            ),
            _currency.priceField(
              strings,
              id: 'option_${index}_price',
              label: strings.surcharge,
              controller: option.price,
            ),
            AllergenChoice(
              chosen: option.allergens,
              prefix: 'option_${index}_',
            ),
          ],
        ),
      ),
    );
  }

  Widget _button({
    required String id,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) => Semantics(
    identifier: 'tavern_menu_admin_$id',
    child: IconButton(
      key: ValueKey('tavern_menu_admin_$id'),
      tooltip: tooltip,
      icon: Icon(icon),
      onPressed: onPressed,
    ),
  );
}
