import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

import '../cubit/menu_admin_cubit.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';

/// Opens the form for [item], or for a new item in the category [categoryId].
///
/// Needs a [MenuAdminCubit] above [context].
Future<void> editMenuItem(
  BuildContext context, {
  required MenuDto menu,
  required String categoryId,
  required bool hasOptions,
  MenuItemDto? item,
}) {
  final cubit = context.read<MenuAdminCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _ItemDialog(
      menu: menu,
      categoryId: categoryId,
      item: item,
      hasOptions: hasOptions,
      send: (request) => cubit.change((menu) => menu.saveItem(request)),
    ),
  );
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    required this.menu,
    required this.categoryId,
    required this.item,
    required this.hasOptions,
    required this.send,
  });

  final MenuDto menu;
  final String categoryId;
  final MenuItemDto? item;

  /// Whether the venue uses choices and extras.
  final bool hasOptions;
  final Future<ApiResult<void>> Function(SaveMenuItemRequest request) send;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _languages = menuLanguages(widget.menu);
  late final _name = TextEditors(widget.item?.name);
  late final _description = TextEditors(widget.item?.description);
  late final _price = TextEditingController();
  late final _currency = CurrencyEditor(widget.menu.currencyCode);
  late String _categoryId = widget.categoryId;
  late final Set<Allergen> _allergens = {...?widget.item?.allergens};

  // In the order in which guests see them.
  late final List<String> _groupIds = [...?widget.item?.optionGroupIds];
  bool _hasPrice = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.item?.price case final price? when !_hasPrice) {
      _hasPrice = true;
      _price.text = MenuAdminStrings.of(context).typedPrice(price);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _price.dispose();
    _currency.dispose();
    super.dispose();
  }

  Future<ApiResult<void>> _send() => widget.send(
    .new(
      id: widget.item?.id,
      categoryId: _categoryId,
      name: _name.value!,
      description: _description.value,
      price: _currency.parse(_price.text)!,
      allergens: _allergens,
      optionGroupIds: widget.hasOptions ? _groupIds : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    return SaveDialog(
      title: widget.item == null ? strings.addItem : strings.editItem,
      send: _send,
      fields: [
        ...nameFields(strings, _name, languages: _languages),
        MoreLanguages(
          prefix: 'tavern_menu_admin',
          shown: _languages,
          onAdd: (language) => setState(() => _languages.add(language)),
        ),
        _currency.priceField(
          strings,
          id: 'price',
          label: strings.price,
          controller: _price,
        ),
        ..._currency.field(strings),
        AllergenChoice(chosen: _allergens),
        if (widget.hasOptions && widget.menu.optionGroups.isNotEmpty)
          _groupChoice(context, strings),
        for (final language in GuestLanguage.values.where(_languages.contains))
          MenuTextField(
            id: 'description_${language.name}',
            label: strings.descriptionIn(language),
            controller: _description.byLanguage[language]!,
            maxLines: 4,
            validator: (text) =>
                text.trim().isEmpty ||
                    isMenuDescription(LocalizedText({language.name: text}))
                ? null
                : strings.invalidDescription,
          ),
        Semantics(
          identifier: 'tavern_menu_admin_category_field',
          child: DropdownButtonFormField<String>(
            key: const ValueKey('tavern_menu_admin_category_field'),
            initialValue: _categoryId,
            isExpanded: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: strings.category,
            ),
            items: [
              for (final category in widget.menu.categories)
                DropdownMenuItem(
                  value: category.id,
                  child: Text(
                    category.name.resolve(strings.name),
                    overflow: .ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => _categoryId = id ?? _categoryId,
          ),
        ),
      ],
    );
  }

  Widget _groupChoice(BuildContext context, MenuAdminStrings strings) => Column(
    crossAxisAlignment: .start,
    spacing: 8,
    children: [
      Text(strings.options, style: Theme.of(context).textTheme.titleSmall),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final group in widget.menu.optionGroups)
            Semantics(
              identifier: 'tavern_menu_admin_group_${group.id}',
              child: FilterChip(
                key: ValueKey('tavern_menu_admin_group_${group.id}'),
                label: Text(group.name.resolve(strings.name)),
                selected: _groupIds.contains(group.id),
                onSelected:
                    _groupIds.length >= maxOptionGroupsPerItem &&
                        !_groupIds.contains(group.id)
                    ? null
                    : (isSelected) => setState(
                        () => isSelected
                            ? _groupIds.add(group.id)
                            : _groupIds.remove(group.id),
                      ),
              ),
            ),
        ],
      ),
    ],
  );
}
