import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/stock_cubit.dart';
import '../shopping_list.dart';
import 'stock_controls.dart';
import 'stock_strings.dart';

/// Opens the form for [item], or for something new.
///
/// Needs a [StockCubit] above [context].
Future<void> editStockItem(BuildContext context, StockItemDto? item) {
  final cubit = context.read<StockCubit>();
  return showRealmDialog(
    context: context,
    canDismiss: false, // A stray tap would lose what is typed.
    builder: (_) => _ItemDialog(cubit: cubit, item: item),
  );
}

/// Something on the menu that can take from the stock: an item, or a choice or
/// an extra.
typedef _User = ({bool isOption, String id});

/// A [_User], with how much it takes each time.
typedef _Use = ({_User user, TextEditingController amount});

/// The end of the ids of what the form shows about [user].
String _idOf(_User user) => user.isOption ? 'option_${user.id}' : user.id;

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({required this.cubit, required this.item});

  final StockCubit cubit;
  final StockItemDto? item;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name);
  final _container = TextEditingController();
  late final _low = TextEditingController(text: '${widget.item?.lowAt ?? 1}');
  late final _supplier = TextEditingController(
    text: widget.item?.ordering.supplier,
  );
  late final _fillTo = TextEditingController(
    text: '${widget.item?.ordering.fillTo ?? ''}',
  );
  final List<_Use> _uses = [];

  /// Who delivers other things already, to pick from.
  late final List<String> _suppliers = switch (widget.cubit.state) {
    StockReady(:final stock) => suppliersOf(stock),
    _ => const [],
  };
  late bool _isPoured = widget.item?.isPoured ?? true;
  bool _isFilled = false;
  ApiResult<MenuDto>? _menu;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMenu());
  }

  Future<void> _loadMenu() async {
    final menu = await widget.cubit.loadMenu();
    // Better the last menu than none, also because its fields check the input.
    if (mounted && (menu.isOk || _menu is! Ok<MenuDto, ApiError>)) {
      setState(() => _menu = menu);
    }
  }

  void _retryMenu() {
    setState(() => _menu = null);
    unawaited(_loadMenu());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final item = widget.item;
    if (_isFilled || item == null) {
      return;
    }
    _isFilled = true;
    final strings = StockStrings.of(context);
    if (item.containerMl case final containerMl?) {
      _container.text = strings.litres(containerMl);
    }
    for (final (_User user, amount) in [
      for (final use in item.uses)
        ((isOption: false, id: use.itemId), use.amount),
      for (final use in item.optionUses)
        ((isOption: true, id: use.optionId), use.amount),
    ]) {
      final text = item.isPoured ? strings.litres(amount) : '$amount';
      _uses.add((user: user, amount: TextEditingController(text: text)));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _container.dispose();
    _low.dispose();
    _supplier.dispose();
    _fillTo.dispose();
    for (final use in _uses) {
      use.amount.dispose();
    }
    super.dispose();
  }

  int _amount(_Use use) =>
      (_isPoured ? parseLitres(use.amount.text) : parseCount(use.amount.text))!;

  /// Whether guests can choose anything. If not, the form leaves the uses of
  /// options alone: the venue may turn them on again.
  bool get _hasOptions => switch (_menu) {
    Ok(:final value) => value.optionGroups.isNotEmpty,
    _ => false,
  };

  Future<ApiResult<void>> _send() async {
    final result = await widget.cubit.change(
      (stock) => stock.save(
        SaveStockItemRequest(
          id: widget.item?.id,
          name: _name.text.trim(),
          containerMl: _isPoured ? parseLitres(_container.text) : null,
          lowAt: parseCount(_low.text)!,
          ordering: StockOrderingDto(
            supplier: switch (_supplier.text.trim()) {
              '' => null,
              final name => name,
            },
            fillTo: parseCount(_fillTo.text),
          ),
          uses: [
            for (final use in _uses)
              if (!use.user.isOption)
                StockUseDto(itemId: use.user.id, amount: _amount(use)),
          ],
          optionUses: _hasOptions
              ? [
                  for (final use in _uses)
                    if (use.user.isOption)
                      StockOptionUseDto(
                        optionId: use.user.id,
                        amount: _amount(use),
                      ),
                ]
              : null,
        ),
      ),
    );
    if (result.errorOrNull case ApiError(code: .notFound, :final fieldErrors)
        when fieldErrors.containsKey('uses')) {
      await _loadMenu(); // Shows which item is gone.
    }
    return result;
  }

  void _add(_User user) => setState(
    () => _uses.add((
      user: user,
      amount: TextEditingController(text: _isPoured ? '' : '1'),
    )),
  );

  void _remove(_Use use) {
    setState(() => _uses.remove(use));
    // Its field is still there until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => use.amount.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    return StockFormDialog(
      title: widget.item == null ? strings.addTitle : strings.edit,
      send: _send,
      children: (save) => [
        stockControl(
          'name_field',
          (key) => RealmTextField(
            key: key,
            controller: _name,
            textCapitalization: .sentences,
            label: strings.nameLabel,
            validator: (text) => normalizeStockName(text ?? '') == null
                ? strings.invalidName
                : null,
          ),
        ),
        // What is counted already cannot become something else.
        if (widget.item == null) ..._kind(strings),
        if (_isPoured)
          StockNumberField(
            id: 'container_field',
            label: strings.containerSize,
            controller: _container,
            isLitres: true,
            isValid: isContainerSize,
          ),
        StockNumberField(
          id: 'low_field',
          label: _isPoured ? strings.lowContainers : strings.lowPieces,
          controller: _low,
          isValid: isStockCount,
        ),
        ..._ordering(strings),
        ...switch (_menu) {
          null => [
            Center(child: RealmSpinner(semanticsLabel: strings.loading)),
          ],
          Ok(:final value) => [_usesOf(strings, value)],
          Err(:final error) => [
            Text(strings.explain(error)),
            stockControl(
              'retry_menu',
              (key) => RealmButton.outline(
                key: key,
                onPressed: _retryMenu,
                child: Text(strings.retry),
              ),
            ),
          ],
        },
      ],
    );
  }

  /// What the shopping list needs to know.
  List<Widget> _ordering(StockStrings strings) => [
    StockNumberField(
      id: 'fill_field',
      label: _isPoured ? strings.fillContainers : strings.fillPieces,
      controller: _fillTo,
      isOptional: true,
      mistake: strings.invalidTarget,
      isValid: (fillTo) =>
          isStockTarget(fillTo, lowAt: parseCount(_low.text) ?? 0),
    ),
    stockControl(
      'supplier_field',
      (key) => RealmTextField(
        key: key,
        controller: _supplier,
        textCapitalization: .sentences,
        label: strings.supplierLabel,
        validator: (text) =>
            (text ?? '').trim().isEmpty || normalizeStockName(text!) != null
            ? null
            : strings.invalidName,
      ),
    ),
    if (_suppliers.isNotEmpty)
      stockControl(
        'pick_supplier',
        (key) => RealmMenuButton<String>.text(
          key: key,
          icon: const Icon(RealmIcons.chevronDown),
          onSelected: (name) => _supplier.text = name,
          options: [
            for (final (index, name) in _suppliers.indexed)
              RealmOption(
                key: ValueKey('tavern_stock_supplier_$index'),
                value: name,
                identifier: 'tavern_stock_supplier_$index',
                child: Text(name),
              ),
          ],
          child: Text(strings.pickSupplier),
        ),
      ),
  ];

  List<Widget> _kind(StockStrings strings) => [
    Wrap(
      spacing: 8,
      children: [
        for (final (id, isPoured, label) in [
          ('poured', true, strings.poured),
          ('pieces', false, strings.byPiece),
        ])
          stockControl(
            'kind_$id',
            (key) => RealmChip(
              key: key,
              selected: _isPoured == isPoured,
              onSelected: (_) => setState(() {
                if (_isPoured != isPoured) {
                  _isPoured = isPoured;
                  // Half a litre is not half a piece.
                  for (final use in _uses) {
                    use.amount.text = isPoured ? '' : '1';
                  }
                }
              }),
              child: Text(label),
            ),
          ),
      ],
    ),
    Text(_isPoured ? strings.pouredHint : strings.byPieceHint),
  ];

  Widget _usesOf(StockStrings strings, MenuDto menu) {
    final items = _names([
      for (final category in menu.categories)
        for (final item in category.items)
          (
            user: (isOption: false, id: item.id),
            name: item.name.resolve(strings.name),
            place: category.name.resolve(strings.name),
          ),
    ]);
    final options = _names([
      for (final group in menu.optionGroups)
        for (final option in group.options)
          (
            user: (isOption: true, id: option.id),
            name:
                '${group.name.resolve(strings.name)}: '
                '${option.name.resolve(strings.name)}',
            place: [
              for (final category in menu.categories)
                for (final item in category.items)
                  if (item.optionGroupIds.contains(group.id))
                    item.name.resolve(strings.name),
            ].take(2).join(', '),
          ),
    ]);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text(strings.uses, style: context.texts.name),
        ),
        for (final use in _uses)
          if (!use.user.isOption)
            _useRow(strings, use, items[use.user] ?? strings.notOnMenu),
        ..._adder('add_use', strings.addUse, items),
        if (_hasOptions) ...[
          for (final use in _uses)
            if (use.user.isOption)
              _useRow(strings, use, options[use.user] ?? strings.notOnMenu),
          ..._adder('add_option_use', strings.addOptionUse, options),
          Text(strings.optionUseHint),
        ],
      ],
    );
  }

  /// A button that adds one of those in [names] that are not there yet.
  List<Widget> _adder(String id, String label, Map<_User, String> names) {
    final used = {for (final use in _uses) use.user};
    return [
      if (names.keys.any((user) => !used.contains(user)))
        stockControl(
          id,
          (key) => RealmMenuButton<_User>.text(
            key: key,
            icon: const Icon(RealmIcons.add),
            onSelected: _add,
            options: [
              for (final MapEntry(key: user, value: name) in names.entries)
                if (!used.contains(user))
                  RealmOption(
                    key: ValueKey('tavern_stock_use_${_idOf(user)}'),
                    value: user,
                    identifier: 'tavern_stock_use_${_idOf(user)}',
                    child: Text(name),
                  ),
            ],
            child: Text(label),
          ),
        ),
    ];
  }

  /// The names of [all]. Two that have the same one also say their place.
  static Map<_User, String> _names(
    List<({_User user, String name, String place})> all,
  ) {
    final counts = <String, int>{};
    for (final (user: _, :name, place: _) in all) {
      counts.update(name, (count) => count + 1, ifAbsent: () => 1);
    }
    return {
      for (final (:user, :name, :place) in all)
        user: counts[name]! > 1 && place.isNotEmpty ? '$name ($place)' : name,
    };
  }

  Widget _useRow(StockStrings strings, _Use use, String name) => Row(
    key: ValueKey('use ${_idOf(use.user)}'),
    crossAxisAlignment: .start,
    children: [
      Expanded(
        child: StockNumberField(
          id: 'amount_${_idOf(use.user)}',
          label: '$name: ${_isPoured ? strings.litresEach : strings.pieceEach}',
          controller: use.amount,
          isLitres: _isPoured,
          isValid: isStockUse,
        ),
      ),
      stockControl(
        'remove_${_idOf(use.user)}',
        (key) => RealmIconButton(
          key: key,
          tooltip: '${strings.remove}: $name',
          icon: const Icon(RealmIcons.close),
          onPressed: () => _remove(use),
        ),
      ),
    ],
  );
}
