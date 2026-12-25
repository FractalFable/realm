import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/cart_cubit.dart';
import '../cubit/table_cubit.dart';
import 'my_orders_page.dart';
import 'order_strings.dart';
import 'quantity_buttons.dart';
import 'table_notice.dart';

/// Opens the cart. Takes no space while the cart is empty. Needs a [CartCubit]
/// above it, and above the app's navigator what [CartPage] needs.
class CartBar extends StatelessWidget {
  /// Creates the bar in the language [languageCode].
  const CartBar({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(languageCode);
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        final total = state.cart.total;
        if (total == null) {
          return const SizedBox.shrink();
        }
        return _BottomBar(
          child: Semantics(
            identifier: 'tavern_order_cart_button',
            child: FilledButton(
              key: const ValueKey('tavern_order_cart_button'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CartPage(languageCode: languageCode),
                ),
              ),
              child: Text(
                state is CartUnsure
                    ? strings.checkArrived
                    : '${strings.open} (${state.cart.count})  '
                          '${strings.price(total)}',
                textAlign: .center,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What the guest is about to order. Shows their orders once the server took
/// it. Needs a [CartCubit], a [TableCubit], and a `MyOrdersCubit` above it.
class CartPage extends StatefulWidget {
  /// Creates the page in the language [languageCode].
  const CartPage({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  late final CartCubit _cubit = context.read();
  late final _note = TextEditingController(text: _cubit.note);
  late final _name = TextEditingController(text: _cubit.pickupName);
  late final _code = TextEditingController(text: _cubit.venueCode);
  bool _hasTried = false;

  @override
  void dispose() {
    _note.dispose();
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  void _place(TableCubit table) {
    setState(() => _hasTried = true);
    // It does nothing while something is missing, and the page says what.
    unawaited(_finish(_cubit.send(table.code)));
  }

  Future<void> _finish(Future<bool> sending) async {
    if (await sending && mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => MyOrdersPage(languageCode: widget.languageCode),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(widget.languageCode);
    return Scaffold(
      appBar: AppBar(title: Text(strings.cart)),
      body: Column(
        children: [
          TableNotice(languageCode: widget.languageCode),
          Expanded(
            child: BlocBuilder<CartCubit, CartState>(
              bloc: _cubit,
              builder: (context, state) => state.cart.isEmpty
                  ? Center(
                      child: Text(
                        state is CartRefused
                            ? strings.explain(state.error)
                            : strings.empty,
                        textAlign: .center,
                      ),
                    )
                  : _cart(state, strings),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cart(CartState state, OrderStrings strings) {
    final textTheme = Theme.of(context).textTheme;
    final noteIsShort = isOrderNoteShort(normalizeOrderNote(_note.text) ?? '');
    final table = context.watch<TableCubit>();
    final hasBadName =
        table.state is TableTakeaway &&
        normalizePickupName(_name.text) == null &&
        (_hasTried || _name.text.trim().isNotEmpty);
    final needsCode = table.state is TableFound && _cubit.needsVenueCode;
    final hasBadCode =
        needsCode && _hasTried && VenueCode.tryParse(_code.text) == null;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                key: const ValueKey('tavern_order_cart_list'),
                padding: const EdgeInsets.all(16),
                children: [
                  for (final MapEntry(key: item, value: quantity)
                      in state.cart.quantities.entries)
                    Padding(
                      key: ValueKey('cart ${item.id}'),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                Text(
                                  item.item.name.resolve(widget.languageCode),
                                  style: textTheme.titleMedium,
                                ),
                                if (item.options.isNotEmpty)
                                  Text(
                                    [
                                      for (final option in item.options)
                                        option.name.resolve(
                                          widget.languageCode,
                                        ),
                                    ].join(', '),
                                  ),
                                Text(
                                  strings.price(
                                    Money(
                                      minorUnits:
                                          item.price.minorUnits * quantity,
                                      currencyCode: item.price.currencyCode,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          QuantityButtons(
                            item: item,
                            languageCode: widget.languageCode,
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (table.state is TableTakeaway)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Semantics(
                        identifier: 'tavern_order_name_field',
                        child: TextField(
                          key: const ValueKey('tavern_order_name_field'),
                          controller: _name,
                          enabled: state.canChange,
                          textCapitalization: .words,
                          autofillHints: const [AutofillHints.name],
                          decoration: InputDecoration(
                            labelText: strings.pickupName,
                            helperText: strings.nameUse,
                            helperMaxLines: 3,
                            errorText: hasBadName ? strings.badName : null,
                            errorMaxLines: 3,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (text) =>
                              setState(() => _cubit.pickupName = text),
                        ),
                      ),
                    ),
                  if (needsCode)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Semantics(
                        identifier: 'tavern_order_code_field',
                        child: TextField(
                          key: const ValueKey('tavern_order_code_field'),
                          controller: _code,
                          enabled: state.canChange,
                          textCapitalization: .characters,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: strings.venueCode,
                            helperText: strings.codeUse,
                            helperMaxLines: 3,
                            errorText: hasBadCode ? strings.badCode : null,
                            errorMaxLines: 3,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (text) =>
                              setState(() => _cubit.venueCode = text),
                        ),
                      ),
                    ),
                  Semantics(
                    identifier: 'tavern_order_note_field',
                    child: TextField(
                      key: const ValueKey('tavern_order_note_field'),
                      controller: _note,
                      enabled: state.canChange,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: .sentences,
                      decoration: InputDecoration(
                        labelText: strings.note,
                        hintText: strings.noteHint,
                        errorText: noteIsShort ? null : strings.noteTooLong,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (text) => setState(() => _cubit.note = text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _BottomBar(
          child: _send(
            state,
            strings,
            table,
            noteIsShort: noteIsShort,
            missing: _hasTried && hasBadName
                ? strings.badName
                : hasBadCode
                ? strings.badCode
                : null,
          ),
        ),
      ],
    );
  }

  Widget _send(
    CartState state,
    OrderStrings strings,
    TableCubit table, {
    required bool noteIsShort,
    required String? missing,
  }) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final message = switch (state) {
      // The field may be out of sight, above a long order.
      _ when missing != null => missing,
      CartUnsure() => strings.unsure,
      CartRefused(:final error) => strings.explain(error),
      CartOpen() || CartSending() => null,
    };
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        if (message != null)
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              key: const ValueKey('tavern_order_message'),
              style: textTheme.bodyMedium?.copyWith(color: colorScheme.error),
            ),
          ),
        if (state.cart.total case final total?)
          Text(
            '${strings.total}: ${strings.price(total)}',
            style: textTheme.titleLarge,
          ),
        if (state is CartUnsure)
          Semantics(
            identifier: 'tavern_order_retry_button',
            child: FilledButton(
              key: const ValueKey('tavern_order_retry_button'),
              onPressed: () => unawaited(_finish(_cubit.retry())),
              child: Text(strings.sendAgain),
            ),
          )
        else
          Semantics(
            identifier: 'tavern_order_place_button',
            child: FilledButton(
              key: const ValueKey('tavern_order_place_button'),
              onPressed: state.canChange && noteIsShort && table.canOrder
                  ? () => _place(table)
                  : null,
              child: state is CartSending
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: strings.sending,
                      ),
                    )
                  : Text(strings.place),
            ),
          ),
      ],
    );
  }
}

/// Keeps [child] above the content, at the bottom of the screen.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 3,
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: SizedBox(width: .infinity, child: child),
          ),
        ),
      ),
    ),
  );
}
