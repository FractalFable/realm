import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/menu_admin_cubit.dart';
import 'menu_admin_controls.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';
import 'option_group_dialog.dart';

/// What guests can choose about items. Everyone can mark options as sold out,
/// and admins can change the rest.
class OptionGroupsSection extends StatelessWidget {
  /// Creates the section for the groups of [menu].
  const OptionGroupsSection({
    required this.menu,
    required this.isAdmin,
    super.key,
  });

  /// Has the groups.
  final MenuDto menu;

  /// Whether to show what only admins can do.
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 32),
        Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          children: [
            Semantics(
              header: true,
              child: Text(strings.options, style: textTheme.headlineSmall),
            ),
            if (isAdmin)
              Semantics(
                identifier: 'tavern_menu_admin_add_group_button',
                child: FilledButton.tonalIcon(
                  key: const ValueKey('tavern_menu_admin_add_group_button'),
                  icon: const Icon(Icons.add),
                  label: Text(strings.addGroup),
                  onPressed: () =>
                      unawaited(editOptionGroup(context, menu: menu)),
                ),
              ),
          ],
        ),
        if (isAdmin) Text(strings.optionsHint),
        for (final group in menu.optionGroups) ..._group(context, group),
      ],
    );
  }

  List<Widget> _group(BuildContext context, OptionGroupDto group) {
    final strings = MenuAdminStrings.of(context);
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final name = group.name.resolve(strings.name);
    return [
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Semantics(
                  header: true,
                  child: Text(name, style: textTheme.titleLarge),
                ),
                Text(
                  strings.picks(group),
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (isAdmin)
            ActionMenu(
              id: 'group_menu_${group.id}',
              name: name,
              actions: {.edit: strings.editGroup, .delete: strings.delete},
              onSelected: (action) => _act(context, group, action),
            ),
        ],
      ),
      const Divider(height: 8),
      for (final option in group.options)
        _Option(key: ValueKey('option ${option.id}'), option: option),
    ];
  }

  Future<void> _act(
    BuildContext context,
    OptionGroupDto group,
    MenuAction action,
  ) async {
    if (action != .delete) {
      await editOptionGroup(context, menu: menu, group: group);
      return;
    }
    final strings = MenuAdminStrings.of(context);
    final cubit = context.read<MenuAdminCubit>();
    if (await confirmDelete(
          context,
          name: group.name.resolve(strings.name),
          text: strings.deleteGroupQuestion,
        ) &&
        context.mounted) {
      await tell(
        context,
        cubit.change((menu) => menu.deleteOptionGroup(group.id)),
      );
    }
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.option, super.key});

  final MenuOptionDto option;

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final name = option.name.resolve(strings.name);
    return Padding(
      key: ValueKey('tavern_menu_admin_option_${option.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(name, style: textTheme.titleMedium),
                Text(
                  [
                    if (option.price.minorUnits == 0)
                      strings.free
                    else
                      '+${strings.formatPrice(option.price)}',
                    for (final allergen in Allergen.values)
                      if (option.allergens.contains(allergen))
                        allergen.label.resolve(strings.name),
                    if (!option.isAvailable) strings.soldOut,
                  ].join(' · '),
                  style: textTheme.bodyMedium?.copyWith(
                    color: option.isAvailable
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.error,
                  ),
                ),
              ],
            ),
          ),
          AvailabilitySwitch(
            id: option.id,
            label: '${strings.onSale}: $name',
            isAvailable: option.isAvailable,
            send: context.read<MenuAdminCubit>().setOptionAvailability,
          ),
        ],
      ),
    );
  }
}
