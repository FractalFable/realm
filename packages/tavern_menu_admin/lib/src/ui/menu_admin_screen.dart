import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/menu_admin_cubit.dart';
import '../files/no_spreadsheet_files.dart'
    if (dart.library.js_interop) '../files/browser_spreadsheet_files.dart';
import '../files/spreadsheet_files.dart';
import 'menu_admin_controls.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';
import 'menu_import_dialog.dart';
import 'menu_item_dialog.dart';
import 'option_groups_section.dart';

/// The menu for staff. Everyone can mark items as sold out, and admins can
/// change the rest.
///
/// Needs a [MenuAdminCubit] above it.
class MenuAdminScreen extends StatelessWidget {
  /// Creates the screen for an admin, or for someone else.
  const MenuAdminScreen({
    required this.isAdmin,
    this.hasOptions = false,
    this.files = const BrowserSpreadsheetFiles(),
    super.key,
  });

  /// Whether to show what only admins can do. The server checks it too.
  final bool isAdmin;

  /// Whether the venue uses choices and extras.
  final bool hasOptions;

  /// Where spreadsheets come from and go to.
  final SpreadsheetFiles files;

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
                  _header(context, strings, menu),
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
                      hasOptions: hasOptions,
                    ),
                  if (hasOptions && (isAdmin || menu.optionGroups.isNotEmpty))
                    OptionGroupsSection(menu: menu, isAdmin: isAdmin),
                ],
              ),
            ),
          ),
        ],
      ),
    };
  }

  Widget _header(
    BuildContext context,
    MenuAdminStrings strings,
    MenuDto menu,
  ) => Wrap(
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
      Wrap(
        crossAxisAlignment: .center,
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
          if (isAdmin) ...[
            Semantics(
              identifier: 'tavern_menu_admin_import_button',
              child: IconButton(
                key: const ValueKey('tavern_menu_admin_import_button'),
                tooltip: strings.importTitle,
                icon: const Icon(Icons.table_view_outlined),
                onPressed: () => unawaited(
                  importMenuFile(
                    context,
                    cubit: context.read<MenuAdminCubit>(),
                    files: files,
                  ),
                ),
              ),
            ),
            Semantics(
              identifier: 'tavern_menu_admin_add_category_button',
              child: FilledButton.icon(
                key: const ValueKey('tavern_menu_admin_add_category_button'),
                icon: const Icon(Icons.add),
                label: Text(strings.addCategory),
                onPressed: () => editMenuCategory(
                  context,
                  title: strings.addCategory,
                  menu: menu,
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
        ],
      ),
    ],
  );

  Future<void> _refresh(BuildContext context) async {
    final strings = MenuAdminStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<MenuAdminCubit>().refresh();
    if (error != null) {
      say(messenger, strings.explain(error));
    }
  }
}

class _Category extends StatelessWidget {
  const _Category({
    required this.menu,
    required this.index,
    required this.category,
    required this.isAdmin,
    required this.hasOptions,
    super.key,
  });

  final MenuDto menu;
  final int index;
  final MenuCategoryDto category;
  final bool isAdmin;
  final bool hasOptions;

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
              ActionMenu(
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
            hasOptions: hasOptions,
          ),
      ],
    );
  }

  Future<void> _act(BuildContext context, MenuAction action) async {
    final strings = MenuAdminStrings.of(context);
    final cubit = context.read<MenuAdminCubit>();
    final id = category.id;
    switch (action) {
      case .addItem:
        await editMenuItem(
          context,
          menu: menu,
          categoryId: id,
          hasOptions: hasOptions,
        );
      case .edit:
        await editMenuCategory(
          context,
          title: strings.editCategory,
          menu: menu,
          current: category,
          send: (name, station) => cubit.change(
            (menu) =>
                menu.saveCategory(.new(id: id, name: name, station: station)),
          ),
        );
      case .up || .down:
        await tell(
          context,
          cubit.change(
            (menu) => menu.moveCategory(.new(id, isUp: action == .up)),
          ),
        );
      case .delete when category.items.isNotEmpty:
        say(ScaffoldMessenger.of(context), strings.notEmpty);
      case .delete:
        if (await confirmDelete(
              context,
              name: category.name.resolve(strings.name),
              text: strings.deleteCategoryQuestion,
            ) &&
            context.mounted) {
          await tell(context, cubit.change((menu) => menu.deleteCategory(id)));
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
    required this.hasOptions,
    super.key,
  });

  final MenuDto menu;
  final MenuCategoryDto category;
  final int index;
  final MenuItemDto item;
  final bool isAdmin;
  final bool hasOptions;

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
                if (menu.groupsOf(item) case final groups
                    when groups.isNotEmpty)
                  Text(
                    [
                      for (final group in groups)
                        group.name.resolve(strings.name),
                    ].join(' · '),
                    style: muted,
                  ),
                Text(
                  switch (item.isAvailable) {
                    false => strings.soldOut,
                    _ when menu.canOrder(item) => strings.onSale,
                    _ => strings.noChoiceLeft,
                  },
                  style: menu.canOrder(item)
                      ? muted
                      : muted?.copyWith(color: colorScheme.error),
                ),
              ],
            ),
          ),
          AvailabilitySwitch(
            id: item.id,
            label: '${strings.onSale}: $name',
            isAvailable: item.isAvailable,
            send: context.read<MenuAdminCubit>().setAvailability,
          ),
          if (isAdmin)
            ActionMenu(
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

  Future<void> _act(BuildContext context, MenuAction action) async {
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
          hasOptions: hasOptions,
        );
      case .up || .down:
        await tell(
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
          await tell(context, cubit.change((menu) => menu.deleteItem(id)));
        }
    }
  }
}
