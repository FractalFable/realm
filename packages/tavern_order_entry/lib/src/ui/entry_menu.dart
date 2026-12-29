import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/order_entry_cubit.dart';
import 'entry_control.dart';
import 'options_sheet.dart';
import 'order_entry_strings.dart';

/// The menu, where every tap adds one. Needs an [OrderEntryCubit] above it.
class const EntryMenu({
  /// What the menu says.
  required final MenuDto menu,

  /// What scrolls away above it, if anything.
  final Widget? header,
  super.key,
}) extends StatefulWidget {
  @override
  State<EntryMenu> createState() => _EntryMenuState();
}

class _EntryMenuState extends State<EntryMenu> {
  final _search = TextEditingController();
  String? _categoryId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Whether somebody could mean [item], in whatever language they know it.
  bool _matches(MenuItemDto item) {
    final words = _search.text.toLowerCase().split(' ');
    final names = item.name.translations.values.join(' ').toLowerCase();
    return words.every(names.contains);
  }

  Future<void> _add(MenuItemDto item) async {
    final cubit = context.read<OrderEntryCubit>();
    final groups = widget.menu.groupsOf(item);
    final options = groups.isEmpty
        ? const <MenuOptionDto>[]
        : await askForOptions(context, item, groups);
    if (options != null && !cubit.isClosed) {
      final entry = CartItem(item, options);
      cubit.setQuantity(entry, cubit.state.cart.quantityOf(entry.id) + 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = OrderEntryStrings.of(context);
    final texts = context.texts;
    final OrderEntry(:cart, :canChange) = context
        .watch<OrderEntryCubit>()
        .state;
    final categories = [
      for (final category in widget.menu.categories)
        if (category.items.isNotEmpty) category,
    ];
    final isSearching = _search.text.trim().isNotEmpty;
    // Somebody who types looks for it everywhere.
    final chosen = isSearching || !categories.any((c) => c.id == _categoryId)
        ? null
        : _categoryId;
    final shown = <Object>[
      for (final category in categories)
        if (chosen == null || chosen == category.id)
          if (category.items.where(_matches).toList() case final items
              when items.isNotEmpty) ...[
            category,
            ...items,
          ],
    ];
    return ListView.builder(
      key: const ValueKey('tavern_entry_menu'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: shown.isEmpty ? 2 : shown.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _top(strings, categories, chosen);
        }
        return switch (shown.elementAtOrNull(index - 1)) {
          final MenuCategoryDto category => Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    category.name.resolve(strings.name),
                    style: texts.name,
                  ),
                ),
                if (!category.isServedNow)
                  Text(
                    strings.notServedNow(category),
                    style: texts.small.copyWith(color: context.colors.inkSoft),
                  ),
              ],
            ),
          ),
          final MenuItemDto item => _item(
            strings,
            item,
            pieces: cart.piecesOf(item),
            canChange: canChange,
          ),
          _ => Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              categories.isEmpty ? strings.emptyMenu : strings.nothingFound,
              textAlign: .center,
            ),
          ),
        };
      },
    );
  }

  Widget _top(
    OrderEntryStrings strings,
    List<MenuCategoryDto> categories,
    String? chosen,
  ) => Column(
    crossAxisAlignment: .stretch,
    spacing: 8,
    children: [
      if (widget.header case final header?)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: header,
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: entryControl(
          'search_field',
          (key) => RealmTextField(
            key: key,
            controller: _search,
            textInputAction: .search,
            label: strings.search,
            prefix: const Icon(RealmIcons.search),
            suffix: _search.text.isEmpty
                ? null
                : RealmIconButton(
                    key: const ValueKey('tavern_entry_clear_button'),
                    tooltip: strings.clear,
                    icon: const Icon(RealmIcons.close),
                    onPressed: () => setState(_search.clear),
                  ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ),
      if (categories.length > 1)
        SingleChildScrollView(
          scrollDirection: .horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 8,
            children: [
              for (final (id, name) in [
                (null, strings.all),
                for (final category in categories)
                  (category.id, category.name.resolve(strings.name)),
              ])
                entryControl(
                  'category_${id ?? 'all'}',
                  (key) => RealmChip(
                    key: key,
                    selected: id == chosen,
                    onSelected: (_) => setState(() {
                      _categoryId = id;
                      _search.clear();
                    }),
                    child: Text(name),
                  ),
                ),
            ],
          ),
        ),
    ],
  );

  Widget _item(
    OrderEntryStrings strings,
    MenuItemDto item, {
    required int pieces,
    required bool canChange,
  }) {
    final canOrder = widget.menu.canOrder(item, atAnyTime: true);
    final allergens = strings.allergens(item.allergens);
    return entryControl(
      'item_${item.id}',
      (key) => RealmTile(
        key: key,
        isEnabled: canOrder && canChange,
        onPressed: () => unawaited(_add(item)),
        title: Text(item.name.resolve(strings.name)),
        subtitle: Text(
          [
            if (canOrder) strings.priceOf(item) else strings.soldOut,
            if (allergens.isNotEmpty) '${strings.contains}: $allergens',
          ].join(' · '),
        ),
        trailing: pieces == 0
            ? const Icon(RealmIcons.add)
            : Text('$pieces ×', style: context.texts.name),
      ),
    );
  }
}
