import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/happy_hours_cubit.dart';
import '../cubit/menu_admin_cubit.dart';
import '../files/no_spreadsheet_files.dart'
    if (dart.library.js_interop) '../files/browser_spreadsheet_files.dart';
import '../files/spreadsheet_files.dart';
import 'happy_hours_section.dart';
import 'menu_admin_controls.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';
import 'menu_import_dialog.dart';
import 'menu_item_dialog.dart';
import 'option_groups_section.dart';
import 'serving_hours_strings.dart';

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
  Widget build(BuildContext context) => isAdmin
      ? BlocProvider(
          create: (context) {
            final menu = context.read<MenuAdminCubit>();
            final happyHours = HappyHoursCubit(
              menu.repository,
              onRefused: menu.onRefused,
              // Things can cost less from this moment.
              onChanged: () => unawaited(menu.refresh()),
            );
            unawaited(happyHours.load());
            return happyHours;
          },
          child: Builder(builder: _build),
        )
      : _build(context);

  Widget _build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    return switch (context.watch<MenuAdminCubit>().state) {
      MenuAdminLoading() => Center(
        child: RealmSpinner(semanticsLabel: strings.loading),
      ),
      MenuAdminFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            Semantics(
              identifier: 'tavern_menu_admin_retry_button',
              child: RealmButton(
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
                  if (isAdmin && menu.categories.isNotEmpty)
                    HappyHoursSection(menu: menu),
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
        child: Text(strings.title, style: context.texts.heading),
      ),
      Wrap(
        crossAxisAlignment: .center,
        spacing: 8,
        children: [
          Semantics(
            identifier: 'tavern_menu_admin_refresh_button',
            child: RealmIconButton(
              key: const ValueKey('tavern_menu_admin_refresh_button'),
              tooltip: strings.refresh,
              icon: const Icon(RealmIcons.refresh),
              onPressed: () => _refresh(context),
            ),
          ),
          if (isAdmin) ...[
            Semantics(
              identifier: 'tavern_menu_admin_import_button',
              child: RealmIconButton(
                key: const ValueKey('tavern_menu_admin_import_button'),
                tooltip: strings.importTitle,
                icon: const Icon(RealmIcons.table),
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
              child: RealmButton(
                key: const ValueKey('tavern_menu_admin_add_category_button'),
                icon: const Icon(RealmIcons.add),
                child: Text(strings.addCategory),
                onPressed: () => editMenuCategory(
                  context,
                  title: strings.addCategory,
                  menu: menu,
                  send: (name, station, hours) =>
                      context.read<MenuAdminCubit>().change(
                        (menu) => menu.saveCategory(
                          .new(
                            id: null,
                            name: name,
                            station: station,
                            hours: hours,
                          ),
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
    final toasts = RealmToasts.of(context);
    final error = await context.read<MenuAdminCubit>().refresh();
    if (isAdmin && context.mounted) {
      unawaited(context.read<HappyHoursCubit>().load());
    }
    if (error != null) {
      say(toasts, strings.explain(error));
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
    final texts = context.texts;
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
                child: Text(name, style: texts.heading),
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
        if (category.hours.isNotEmpty)
          Text(
            ServingHoursStrings.of(context).describe(category.hours),
            key: ValueKey('tavern_menu_admin_hours_${category.id}'),
            style: texts.body.copyWith(color: context.colors.inkSoft),
          ),
        const RealmDivider(space: 8),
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
          send: (name, station, hours) => cubit.change(
            (menu) => menu.saveCategory(
              .new(id: id, name: name, station: station, hours: hours),
            ),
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
        say(RealmToasts.of(context), strings.notEmpty);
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
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final name = item.name.resolve(strings.name);
    final muted = texts.body.copyWith(color: colors.inkSoft);
    return Padding(
      key: ValueKey('tavern_menu_admin_item_${item.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(name, style: texts.name),
                Text(
                  [
                    strings.formatPrice(item.price),
                    if (item.priceNow case final price?)
                      strings.priceNow(price),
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
                    _ when menu.canOrder(item, atAnyTime: true) =>
                      strings.onSale,
                    _ => strings.noChoiceLeft,
                  },
                  style: menu.canOrder(item, atAnyTime: true)
                      ? muted
                      : muted.copyWith(color: colors.danger),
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
