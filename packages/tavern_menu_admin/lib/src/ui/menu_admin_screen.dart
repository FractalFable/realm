import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/menu_admin_cubit.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';
import 'menu_item_dialog.dart';

/// The menu for staff. Everyone can mark items as sold out, and admins can
/// change the rest.
///
/// Needs a [MenuAdminCubit] above it.
class MenuAdminScreen extends StatelessWidget {
  /// Creates the screen for an admin, or for someone else.
  const MenuAdminScreen({required this.isAdmin, super.key});

  /// Whether to show what only admins can do. The server checks it too.
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    return switch (context.watch<MenuAdminCubit>().state) {
      MenuAdminLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: strings.loading),
      ),
      MenuAdminFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            Semantics(
              identifier: 'tavern_menu_admin_retry_button',
              child: FilledButton(
                key: const ValueKey('tavern_menu_admin_retry_button'),
                onPressed: context.read<MenuAdminCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      MenuAdminReady(:final menu) => ListView(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  _header(context, strings),
                  if (menu.categories.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        isAdmin ? strings.emptyAdmin : strings.empty,
                        textAlign: .center,
                      ),
                    ),
                  for (final (index, category) in menu.categories.indexed)
                    _Category(
                      key: ValueKey('category ${category.id}'),
                      menu: menu,
                      index: index,
                      category: category,
                      isAdmin: isAdmin,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    };
  }

  Widget _header(BuildContext context, MenuAdminStrings strings) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text(
          strings.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      Row(
        mainAxisSize: .min,
        spacing: 8,
        children: [
          Semantics(
            identifier: 'tavern_menu_admin_refresh_button',
            child: IconButton(
              key: const ValueKey('tavern_menu_admin_refresh_button'),
              tooltip: strings.refresh,
              icon: const Icon(Icons.refresh),
              onPressed: () => _refresh(context),
            ),
          ),
          if (isAdmin)
            Semantics(
              identifier: 'tavern_menu_admin_add_category_button',
              child: FilledButton.icon(
                key: const ValueKey('tavern_menu_admin_add_category_button'),
                icon: const Icon(Icons.add),
                label: Text(strings.addCategory),
                onPressed: () => editMenuCategory(
                  context,
                  title: strings.addCategory,
                  send: (name, station) =>
                      context.read<MenuAdminCubit>().change(
                        (menu) => menu.saveCategory(
                          .new(id: null, name: name, station: station),
                        ),
                      ),
                ),
              ),
            ),
        ],
      ),
    ],
  );

  Future<void> _refresh(BuildContext context) async {
    final strings = MenuAdminStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<MenuAdminCubit>().refresh();
    if (error != null) {
      _say(messenger, strings.explain(error));
    }
  }
}

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Waits for [change], and says so if it failed. The app itself deals with
/// errors about the session.
Future<void> _tell(BuildContext context, Future<ApiResult<void>> change) async {
  final strings = MenuAdminStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  if ((await change).errorOrNull case final error?
      when error.code != .unauthorized && error.code != .forbidden) {
    _say(messenger, strings.explain(error));
  }
}

enum _Action {
  addItem(Icons.add),
  edit(Icons.edit_outlined),
  up(Icons.arrow_upward),
  down(Icons.arrow_downward),
  delete(Icons.delete_outlined);

  const _Action(this.icon);

  final IconData icon;
}

class _Category extends StatelessWidget {
  const _Category({
    required this.menu,
    required this.index,
    required this.category,
    required this.isAdmin,
    super.key,
  });

  final MenuDto menu;
  final int index;
  final MenuCategoryDto category;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final name = category.name.resolve(strings.name);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(name, style: textTheme.titleLarge),
              ),
            ),
            if (isAdmin)
              _ActionMenu(
                id: 'category_menu_${category.id}',
                name: name,
                actions: {
                  .addItem: strings.addItem,
                  .edit: strings.editCategory,
                  if (index > 0) .up: strings.moveUp,
                  if (index < menu.categories.length - 1)
                    .down: strings.moveDown,
                  .delete: strings.delete,
                },
                onSelected: (action) => _act(context, action),
              ),
          ],
        ),
        const Divider(height: 8),
        if (category.items.isEmpty) Text(strings.noItems),
        for (final (index, item) in category.items.indexed)
          _Item(
            key: ValueKey('item ${item.id}'),
            menu: menu,
            category: category,
            index: index,
            item: item,
            isAdmin: isAdmin,
          ),
      ],
    );
  }

  Future<void> _act(BuildContext context, _Action action) async {
    final strings = MenuAdminStrings.of(context);
    final cubit = context.read<MenuAdminCubit>();
    final id = category.id;
    switch (action) {
      case .addItem:
        await editMenuItem(context, menu: menu, categoryId: id);
      case .edit:
        await editMenuCategory(
          context,
          title: strings.editCategory,
          current: category,
          send: (name, station) => cubit.change(
            (menu) =>
                menu.saveCategory(.new(id: id, name: name, station: station)),
          ),
        );
      case .up || .down:
        await _tell(
          context,
          cubit.change(
            (menu) => menu.moveCategory(.new(id, isUp: action == .up)),
          ),
        );
      case .delete when category.items.isNotEmpty:
        _say(ScaffoldMessenger.of(context), strings.notEmpty);
      case .delete:
        if (await confirmDelete(
              context,
              name: category.name.resolve(strings.name),
              text: strings.deleteCategoryQuestion,
            ) &&
            context.mounted) {
          await _tell(context, cubit.change((menu) => menu.deleteCategory(id)));
        }
    }
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.menu,
    required this.category,
    required this.index,
    required this.item,
    required this.isAdmin,
    super.key,
  });

  final MenuDto menu;
  final MenuCategoryDto category;
  final int index;
  final MenuItemDto item;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final name = item.name.resolve(strings.name);
    final muted = textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return Padding(
      key: ValueKey('tavern_menu_admin_item_${item.id}'),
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
                    strings.formatPrice(item.price),
                    for (final allergen in Allergen.values)
                      if (item.allergens.contains(allergen))
                        allergen.label.resolve(strings.name),
                  ].join(' · '),
                  style: muted,
                ),
                Text(
                  item.isAvailable ? strings.onSale : strings.soldOut,
                  style: item.isAvailable
                      ? muted
                      : muted?.copyWith(color: colorScheme.error),
                ),
              ],
            ),
          ),
          _AvailabilitySwitch(
            id: item.id,
            label: '${strings.onSale}: $name',
            isAvailable: item.isAvailable,
          ),
          if (isAdmin)
            _ActionMenu(
              id: 'item_menu_${item.id}',
              name: name,
              actions: {
                .edit: strings.editItem,
                if (index > 0) .up: strings.moveUp,
                if (index < category.items.length - 1) .down: strings.moveDown,
                .delete: strings.delete,
              },
              onSelected: (action) => _act(context, action),
            ),
        ],
      ),
    );
  }

  Future<void> _act(BuildContext context, _Action action) async {
    final strings = MenuAdminStrings.of(context);
    final cubit = context.read<MenuAdminCubit>();
    final id = item.id;
    switch (action) {
      case .edit || .addItem:
        await editMenuItem(
          context,
          menu: menu,
          categoryId: category.id,
          item: item,
        );
      case .up || .down:
        await _tell(
          context,
          cubit.change((menu) => menu.moveItem(.new(id, isUp: action == .up))),
        );
      case .delete:
        if (await confirmDelete(
              context,
              name: item.name.resolve(strings.name),
              text: strings.deleteQuestion,
            ) &&
            context.mounted) {
          await _tell(context, cubit.change((menu) => menu.deleteItem(id)));
        }
    }
  }
}

/// On while the item is on sale. It shows the new position at once, and jumps
/// back if the server says no.
class _AvailabilitySwitch extends StatefulWidget {
  const _AvailabilitySwitch({
    required this.id,
    required this.label,
    required this.isAvailable,
  });

  final String id;
  final String label;
  final bool isAvailable;

  @override
  State<_AvailabilitySwitch> createState() => _AvailabilitySwitchState();
}

class _AvailabilitySwitchState extends State<_AvailabilitySwitch> {
  bool? _wanted;

  Future<void> _set(bool value) async {
    if (_wanted != null) {
      return; // One at a time, so that the last answer is about the last tap.
    }
    setState(() => _wanted = value);
    await _tell(
      context,
      context.read<MenuAdminCubit>().setAvailability(
        widget.id,
        isAvailable: value,
      ),
    );
    if (mounted) {
      setState(() => _wanted = null);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_menu_admin_available_${widget.id}',
    label: widget.label,
    child: Switch(
      key: ValueKey('tavern_menu_admin_available_${widget.id}'),
      value: _wanted ?? widget.isAvailable,
      onChanged: (value) => unawaited(_set(value)),
    ),
  );
}

class _ActionMenu extends StatelessWidget {
  const _ActionMenu({
    required this.id,
    required this.name,
    required this.actions,
    required this.onSelected,
  });

  final String id;
  final String name;
  final Map<_Action, String> actions;
  final ValueChanged<_Action> onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_menu_admin_$id',
    child: PopupMenuButton<_Action>(
      key: ValueKey('tavern_menu_admin_$id'),
      tooltip: '${MenuAdminStrings.of(context).actions}: $name',
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final MapEntry(key: action, value: label) in actions.entries)
          PopupMenuItem(
            key: ValueKey('tavern_menu_admin_${action.name}'),
            value: action,
            child: Semantics(
              identifier: 'tavern_menu_admin_${action.name}',
              child: Row(
                spacing: 12,
                children: [
                  Icon(action.icon),
                  Flexible(child: Text(label)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
