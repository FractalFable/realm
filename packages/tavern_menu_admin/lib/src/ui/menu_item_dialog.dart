import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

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
      send: (request) => cubit.change((menu) => menu.saveItem(request)),
    ),
  );
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    required this.menu,
    required this.categoryId,
    required this.item,
    required this.send,
  });

  final MenuDto menu;
  final String categoryId;
  final MenuItemDto? item;
  final Future<ApiResult<void>> Function(SaveMenuItemRequest request) send;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditors(widget.item?.name);
  late final _description = TextEditors(widget.item?.description);
  late final _price = TextEditingController();
  late final _currency = TextEditingController(text: _menuCurrency ?? 'EUR');
  late String _categoryId = widget.categoryId;
  late final Set<Allergen> _allergens = {...?widget.item?.allergens};
  bool _hasPrice = false;

  /// What every price on the menu is in, or `null` if there is none yet.
  String? get _menuCurrency => widget.menu.categories
      .expand((category) => category.items)
      .firstOrNull
      ?.price
      .currencyCode;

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

  String? get _currencyCode {
    if (_menuCurrency case final code?) {
      return code; // Also an old one, such as from an import.
    }
    final code = _currency.text.trim().toUpperCase();
    return Money.isCurrency(code) ? code : null;
  }

  Money? get _money => Money.tryParse(
    _price.text,
    currencyCode: _currencyCode ?? 'EUR', // Its own field shows that error.
  );

  Future<ApiResult<void>> _send() => widget.send(
    .new(
      id: widget.item?.id,
      categoryId: _categoryId,
      name: _name.value!,
      description: _description.value,
      price: _money!,
      allergens: _allergens,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final menuCurrency = _menuCurrency;
    return SaveDialog(
      title: widget.item == null ? strings.addItem : strings.editItem,
      send: _send,
      fields: [
        ...nameFields(strings, _name),
        MenuTextField(
          id: 'price',
          label: strings.price,
          controller: _price,
          suffix: menuCurrency,
          keyboardType: const .numberWithOptions(decimal: true),
          validator: (_) => switch (_money) {
            final price? when isMenuPrice(price.minorUnits) => null,
            _ => '${strings.invalidPrice} ${_examplePrice(strings)}.',
          },
        ),
        if (menuCurrency == null)
          MenuTextField(
            id: 'currency',
            label: strings.currency,
            controller: _currency,
            validator: (_) =>
                _currencyCode == null ? strings.invalidCurrency : null,
          ),
        _allergenChoice(context, strings),
        for (final (language, label) in [
          ('en', strings.descriptionEn),
          ('sl', strings.descriptionSl),
        ])
          MenuTextField(
            id: 'description_$language',
            label: label,
            controller: _description.byLanguage[language]!,
            maxLines: 4,
            validator: (text) =>
                text.trim().isEmpty ||
                    isMenuDescription(LocalizedText({language: text}))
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

  String _examplePrice(MenuAdminStrings strings) {
    final digits = Money(
      minorUnits: 0,
      currencyCode: _currencyCode ?? 'EUR',
    ).decimalDigits;
    return strings.typedPrice(
      Money(
        minorUnits: int.parse('4'.padRight(digits + 1, '5')),
        currencyCode: _currencyCode ?? 'EUR',
      ),
    );
  }

  Widget _allergenChoice(BuildContext context, MenuAdminStrings strings) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(strings.allergens, style: textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final allergen in Allergen.values)
              Semantics(
                identifier: 'tavern_menu_admin_allergen_${allergen.name}',
                child: FilterChip(
                  key: ValueKey('tavern_menu_admin_allergen_${allergen.name}'),
                  label: Text(allergen.label.resolve(strings.name)),
                  selected: _allergens.contains(allergen),
                  onSelected: (isSelected) => setState(
                    () => isSelected
                        ? _allergens.add(allergen)
                        : _allergens.remove(allergen),
                  ),
                ),
              ),
          ],
        ),
        if (_allergens.isEmpty)
          Text(strings.noAllergens, style: textTheme.bodySmall),
      ],
    );
  }
}
