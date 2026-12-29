import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/stock_cubit.dart';
import '../print/shopping_page.dart';
import '../shopping_list.dart';
import 'stock_controls.dart';
import 'stock_strings.dart';

/// Shows what is running low as a list for each supplier, to copy or print.
///
/// Needs a [StockCubit] above [context]. The lists change with the stock.
Future<void> showShoppingLists(
  BuildContext context, {
  required String venueName,
  required bool Function(String html) onPrint,
}) {
  final cubit = context.read<StockCubit>();
  return showRealmDialog(
    context: context,
    builder: (context) {
      final strings = StockStrings.of(context);
      return RealmDialog(
        key: const ValueKey('tavern_stock_shopping_dialog'),
        title: Text(strings.shoppingList),
        content: SizedBox(
          width: 480,
          child: BlocBuilder<StockCubit, StockState>(
            bloc: cubit,
            builder: (context, state) => switch (state) {
              StockReady(:final stock, :final staleBecause) => _Lists(
                lists: shoppingLists(stock),
                isStale: staleBecause != null,
                venueName: venueName,
                onPrint: onPrint,
              ),
              StockLoading() => Center(
                child: RealmSpinner(semanticsLabel: strings.loading),
              ),
              StockFailure(:final error) => Text(strings.explain(error)),
            },
          ),
        ),
        actions: [
          stockControl(
            'close_button',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: () => Navigator.pop(context),
              child: Text(strings.close),
            ),
          ),
        ],
      );
    },
  );
}

class _Lists extends StatelessWidget {
  const _Lists({
    required this.lists,
    required this.isStale,
    required this.venueName,
    required this.onPrint,
  });

  final List<ShoppingList> lists;
  final bool isStale;
  final String venueName;
  final bool Function(String html) onPrint;

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    final isIncomplete = lists.any(
      (list) =>
          list.supplier == null ||
          list.items.any((item) => item.missing == null),
    );
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        if (isStale)
          Semantics(
            liveRegion: true,
            child: Text(
              strings.stale,
              style: TextStyle(color: context.colors.danger),
            ),
          ),
        if (lists.isEmpty) Text(strings.nothingLow),
        for (final (index, list) in lists.indexed) ...[
          if (index > 0) const RealmDivider(),
          _SupplierList(
            key: ValueKey('supplier ${list.supplier?.toLowerCase() ?? ''}'),
            id: '$index',
            list: list,
            venueName: venueName,
            onPrint: onPrint,
          ),
        ],
        if (isIncomplete) Text(strings.shoppingHint),
      ],
    );
  }
}

class _SupplierList extends StatefulWidget {
  const _SupplierList({
    required this.id,
    required this.list,
    required this.venueName,
    required this.onPrint,
    super.key,
  });

  /// The end of the names of its buttons.
  final String id;
  final ShoppingList list;
  final String venueName;
  final bool Function(String html) onPrint;

  @override
  State<_SupplierList> createState() => _SupplierListState();
}

class _SupplierListState extends State<_SupplierList> {
  /// What was copied. If the list has changed since, that is no longer it.
  String? _copied;
  String? _problem;

  String _text(StockStrings strings) =>
      widget.list.items.map(strings.toGet).join('\n');

  Future<void> _copy(StockStrings strings) async {
    final text = _text(strings);
    var isCopied = true;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      isCopied = false;
    }
    if (mounted) {
      setState(() {
        _copied = isCopied ? text : null;
        _problem = isCopied ? null : strings.cannotCopy;
      });
    }
  }

  void _print(StockStrings strings) {
    final isOpen = widget.onPrint(
      shoppingPage(
        widget.list,
        venueName: widget.venueName,
        day: DateTime.now(),
        strings: strings,
      ),
    );
    setState(() => _problem = isOpen ? null : strings.cannotPrint);
  }

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    final supplier = widget.list.supplier ?? strings.noSupplier;
    final isCopied = _copied == _text(strings);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(supplier, style: context.texts.name),
        ),
        for (final item in widget.list.items) _row(context, strings, item),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _button(
              'copy',
              isCopied ? RealmIcons.check : RealmIcons.copy,
              isCopied ? strings.copied : strings.copy,
              supplier,
              () => _copy(strings),
            ),
            _button(
              'print',
              RealmIcons.printer,
              strings.printIt,
              supplier,
              () => _print(strings),
            ),
          ],
        ),
        if (_problem case final problem?)
          Semantics(
            liveRegion: true,
            child: Text(
              problem,
              key: const ValueKey('tavern_stock_shopping_problem'),
              style: TextStyle(color: context.colors.danger),
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, StockStrings strings, StockItemDto item) =>
      MergeSemantics(
        child: Row(
          key: ValueKey('to get ${item.id}'),
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(strings.nameWithSize(item)),
                  Text(
                    '${strings.left}: ${item.level.inStock}',
                    style: context.texts.small,
                  ),
                ],
              ),
            ),
            Text(switch (item.missing) {
              final count? => '$count ×',
              null => strings.howMany,
            }, style: context.texts.figure),
          ],
        ),
      );

  // Every supplier has the same buttons, so they also say whose list it is.
  Widget _button(
    String id,
    IconData icon,
    String label,
    String supplier,
    VoidCallback onPressed,
  ) => stockControl(
    '${id}_${widget.id}',
    (key) => RealmButton.outline(
      key: key,
      icon: Icon(icon),
      onPressed: onPressed,
      child: Text(label, semanticsLabel: '$label: $supplier'),
    ),
  );
}
