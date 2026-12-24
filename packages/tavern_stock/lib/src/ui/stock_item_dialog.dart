import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/stock_cubit.dart';
import 'stock_controls.dart';
import 'stock_strings.dart';

/// Opens the form for [item], or for something new.
///
/// Needs a [StockCubit] above [context].
Future<void> editStockItem(BuildContext context, StockItemDto? item) {
  final cubit = context.read<StockCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _ItemDialog(cubit: cubit, item: item),
  );
}

/// An item on the menu, with how much of it one serving takes.
typedef _Use = ({String itemId, TextEditingController amount});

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
  final List<_Use> _uses = [];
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
    for (final StockUseDto(:itemId, :amount) in item.uses) {
      final text = item.isPoured ? strings.litres(amount) : '$amount';
      _uses.add((itemId: itemId, amount: TextEditingController(text: text)));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _container.dispose();
    _low.dispose();
    for (final use in _uses) {
      use.amount.dispose();
    }
    super.dispose();
  }

  int _amount(String text) =>
      (_isPoured ? parseLitres(text) : parseCount(text))!;

  Future<ApiResult<void>> _send() async {
    final result = await widget.cubit.change(
      (stock) => stock.save(
        SaveStockItemRequest(
          id: widget.item?.id,
          name: _name.text.trim(),
          containerMl: _isPoured ? parseLitres(_container.text) : null,
          lowAt: parseCount(_low.text)!,
          uses: [
            for (final (:itemId, :amount) in _uses)
              StockUseDto(itemId: itemId, amount: _amount(amount.text)),
          ],
        ),
      ),
    );
    if (result.errorOrNull case ApiError(code: .notFound, :final fieldErrors)
        when fieldErrors.containsKey('uses')) {
      await _loadMenu(); // Shows which item is gone.
    }
    return result;
  }

  void _add(String itemId) => setState(
    () => _uses.add((
      itemId: itemId,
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
          (key) => TextFormField(
            key: key,
            controller: _name,
            textCapitalization: .sentences,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: strings.nameLabel,
              errorMaxLines: 3,
            ),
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
        ...switch (_menu) {
          null => [
            Center(
              child: CircularProgressIndicator(semanticsLabel: strings.loading),
            ),
          ],
          Ok(:final value) => [_usesOf(strings, value)],
          Err(:final error) => [
            Text(strings.explain(error)),
            stockControl(
              'retry_menu',
              (key) => OutlinedButton(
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
            (key) => ChoiceChip(
              key: key,
              label: Text(label),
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
            ),
          ),
      ],
    ),
    Text(_isPoured ? strings.pouredHint : strings.byPieceHint),
  ];

  Widget _usesOf(StockStrings strings, MenuDto menu) {
    final names = _names(strings, menu);
    final used = {for (final use in _uses) use.itemId};
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text(
            strings.uses,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        for (final use in _uses)
          _useRow(strings, use, names[use.itemId] ?? strings.notOnMenu),
        if (names.keys.any((id) => !used.contains(id)))
          stockControl(
            'add_use',
            (key) => PopupMenuButton<String>(
              key: key,
              tooltip: strings.addUse,
              onSelected: _add,
              itemBuilder: (_) => [
                for (final MapEntry(key: id, value: name) in names.entries)
                  if (!used.contains(id))
                    PopupMenuItem(
                      key: ValueKey('tavern_stock_use_$id'),
                      value: id,
                      child: Semantics(
                        identifier: 'tavern_stock_use_$id',
                        child: Text(name),
                      ),
                    ),
              ],
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add),
                title: Text(strings.addUse),
              ),
            ),
          ),
      ],
    );
  }

  /// The items on [menu] by id. Two with the same name also say their category.
  static Map<String, String> _names(StockStrings strings, MenuDto menu) {
    final all = [
      for (final category in menu.categories)
        for (final item in category.items)
          (
            id: item.id,
            name: item.name.resolve(strings.name),
            category: category.name.resolve(strings.name),
          ),
    ];
    final counts = <String, int>{};
    for (final (id: _, :name, category: _) in all) {
      counts.update(name, (count) => count + 1, ifAbsent: () => 1);
    }
    return {
      for (final (:id, :name, :category) in all)
        id: counts[name]! > 1 ? '$name ($category)' : name,
    };
  }

  Widget _useRow(StockStrings strings, _Use use, String name) => Row(
    key: ValueKey('use ${use.itemId}'),
    crossAxisAlignment: .start,
    children: [
      Expanded(
        child: StockNumberField(
          id: 'amount_${use.itemId}',
          label: '$name: ${_isPoured ? strings.litresEach : strings.pieceEach}',
          controller: use.amount,
          isLitres: _isPoured,
          isValid: isStockUse,
        ),
      ),
      stockControl(
        'remove_${use.itemId}',
        (key) => IconButton(
          key: key,
          tooltip: '${strings.remove}: $name',
          icon: const Icon(Icons.close),
          onPressed: () => _remove(use),
        ),
      ),
    ],
  );
}
