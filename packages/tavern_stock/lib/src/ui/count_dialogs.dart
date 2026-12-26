import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/stock_cubit.dart';
import 'stock_controls.dart';
import 'stock_strings.dart';

/// Asks how much of [item] there really is.
///
/// Needs a [StockCubit] above [context].
Future<void> showCount(BuildContext context, StockItemDto item) =>
    _show(context, item, isDelivery: false);

/// Asks how much of [item] was delivered.
///
/// Needs a [StockCubit] above [context].
Future<void> showDelivery(BuildContext context, StockItemDto item) =>
    _show(context, item, isDelivery: true);

Future<void> _show(
  BuildContext context,
  StockItemDto item, {
  required bool isDelivery,
}) {
  final cubit = context.read<StockCubit>();
  return showRealmDialog(
    context: context,
    canDismiss: false, // A stray tap would lose what is typed.
    builder: (_) =>
        _NumbersDialog(cubit: cubit, item: item, isDelivery: isDelivery),
  );
}

class _NumbersDialog extends StatefulWidget {
  const _NumbersDialog({
    required this.cubit,
    required this.item,
    required this.isDelivery,
  });

  final StockCubit cubit;
  final StockItemDto item;
  final bool isDelivery;

  @override
  State<_NumbersDialog> createState() => _NumbersDialogState();
}

class _NumbersDialogState extends State<_NumbersDialog> {
  // Empty, so that people count instead of believing the estimate.
  final _count = TextEditingController();
  final _open = TextEditingController();

  @override
  void dispose() {
    _count.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    final StockItemDto(:id, :name, :isPoured, :containerMl) = widget.item;
    final isDelivery = widget.isDelivery;
    return StockFormDialog(
      title: '${isDelivery ? strings.receive : strings.count}: $name',
      send: () => widget.cubit.change((stock) {
        final count = parseCount(_count.text)!;
        return isDelivery
            ? stock.receive(id, count)
            : stock.count(
                id,
                StockLevel(
                  inStock: count,
                  openMl: isPoured ? parseLitres(_open.text)! : 0,
                ),
              );
      }),
      children: (save) => [
        StockNumberField(
          id: 'count_field',
          label: isDelivery
              ? strings.cameNow
              : isPoured
              ? strings.fullNow
              : strings.piecesNow,
          controller: _count,
          isValid: (count) =>
              isStockCount(count) && !(isDelivery && count == 0),
          onSubmitted: save,
        ),
        if (isPoured && !isDelivery)
          StockNumberField(
            id: 'open_field',
            label: strings.openNow,
            controller: _open,
            isLitres: true,
            isValid: (ml) => ml <= containerMl!,
            onSubmitted: save,
          ),
      ],
    );
  }
}
