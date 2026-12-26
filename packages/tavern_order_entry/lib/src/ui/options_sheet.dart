import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'entry_control.dart';
import 'order_entry_strings.dart';

/// Asks which options of [groups] the guests want for [item]. Returns `null` if
/// nobody wants it after all.
Future<List<MenuOptionDto>?> askForOptions(
  BuildContext context,
  MenuItemDto item,
  List<OptionGroupDto> groups,
) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _OptionsSheet(item: item, groups: groups),
);

class const _OptionsSheet({
  required final MenuItemDto item,
  required final List<OptionGroupDto> groups,
}) extends StatefulWidget {
  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  final Set<String> _picked = {};

  void _toggle(OptionGroupDto group, MenuOptionDto option) => setState(() {
    if (_picked.remove(option.id)) {
      return;
    }
    if (group.max == 1) {
      // Another one takes its place.
      _picked.removeAll(group.options.map((option) => option.id));
    }
    _picked.add(option.id);
  });

  @override
  Widget build(BuildContext context) {
    final strings = OrderEntryStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final options = pickOptions(widget.groups, _picked);
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Semantics(
                    header: true,
                    child: Text(
                      widget.item.name.resolve(strings.name),
                      style: textTheme.titleLarge,
                    ),
                  ),
                ),
                for (final group in widget.groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Text(
                      '${group.name.resolve(strings.name)} · '
                      '${strings.howMany(group)}',
                      style: textTheme.titleSmall,
                    ),
                  ),
                  for (final option in group.options)
                    _option(strings, group, option),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: entryControl(
              'options_add_button',
              (key) => FilledButton(
                key: key,
                onPressed: options == null
                    ? null
                    : () => Navigator.pop(context, options),
                child: Text(
                  options == null
                      ? strings.pickFirst
                      : '${strings.add}  ${strings.price(CartItem(widget.item, options).price)}',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _option(
    OrderEntryStrings strings,
    OptionGroupDto group,
    MenuOptionDto option,
  ) {
    final isPicked = _picked.contains(option.id);
    final count = group.options.where((o) => _picked.contains(o.id)).length;
    final canPick =
        option.isAvailable && (isPicked || group.max == 1 || count < group.max);
    final allergens = strings.allergens(option.allergens);
    final details = [
      if (!option.isAvailable)
        strings.soldOut
      else if (option.price.minorUnits > 0)
        '+ ${strings.price(option.price)}',
      if (allergens.isNotEmpty) '${strings.contains}: $allergens',
    ];
    return entryControl(
      'option_${option.id}',
      (key) => CheckboxListTile(
        key: key,
        controlAffinity: .leading,
        checkboxShape: group.max == 1 ? const CircleBorder() : null,
        value: isPicked,
        onChanged: canPick ? (_) => _toggle(group, option) : null,
        title: Text(option.name.resolve(strings.name)),
        subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      ),
    );
  }
}
