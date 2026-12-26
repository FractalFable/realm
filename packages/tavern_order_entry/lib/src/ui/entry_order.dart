import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/order_entry_cubit.dart';
import 'entry_control.dart';
import 'order_entry_strings.dart';

/// What is in the order so far, and the button that sends it. All of it
/// scrolls, so that it also fits a phone on its side. Needs an
/// [OrderEntryCubit] above it.
class const EntryOrder({
  /// Lets staff choose the table.
  required final Widget header,

  /// Called when somebody sends the order, with the answer that is to come.
  required final ValueChanged<Future<OrderDto?>> onSend,
  super.key,
}) extends StatefulWidget {
  @override
  State<EntryOrder> createState() => _EntryOrderState();
}

class _EntryOrderState extends State<EntryOrder> {
  late final OrderEntryCubit _cubit = context.read();
  late final _note = TextEditingController(text: _cubit.note);
  late final _name = TextEditingController(text: _cubit.guestName);

  @override
  void dispose() {
    _note.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = OrderEntryStrings.of(context);
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final state = context.watch<OrderEntryCubit>().state;
    final OrderEntry(:cart, :progress, :canChange) = state;
    final isNoteShort = isOrderNoteShort(normalizeOrderNote(_note.text) ?? '');
    final needsName =
        state.isWithoutTable && normalizePickupName(_name.text) == null;
    final message = switch (progress) {
      // The top of the page says that already.
      EntryRefused(error: ApiError(code: .notFound)) when state.isTableGone =>
        null,
      EntryRefused(:final error) => strings.explain(error),
      EntryUnsure() => strings.unsure,
      EntryOpen() || EntrySending() => null,
    };
    return ListView(
      key: const ValueKey('tavern_entry_order'),
      padding: const EdgeInsets.all(16),
      children: [
        widget.header,
        if (state.isWithoutTable) ...[
          const SizedBox(height: 8),
          entryControl(
            'name_field',
            (key) => RealmTextField(
              key: key,
              controller: _name,
              enabled: canChange,
              textCapitalization: .words,
              label: strings.guestName,
              error: needsName && _name.text.trim().isNotEmpty
                  ? strings.nameInvalid
                  : null,
              onChanged: (text) => setState(() => _cubit.guestName = text),
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (cart.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(strings.emptyOrder),
          ),
        for (final MapEntry(key: item, value: quantity)
            in cart.quantities.entries)
          _line(strings, item, quantity, canChange: canChange),
        const SizedBox(height: 8),
        entryControl(
          'note_field',
          (key) => RealmTextField(
            key: key,
            controller: _note,
            enabled: canChange,
            minLines: 1,
            maxLines: 4,
            textCapitalization: .sentences,
            label: strings.note,
            error: isNoteShort ? null : strings.noteTooLong,
            onChanged: (text) => setState(() => _cubit.note = text),
          ),
        ),
        const SizedBox(height: 16),
        if (cart.total case final total?)
          Text(
            '${strings.total}: ${strings.price(total)}',
            style: texts.figure,
          ),
        Semantics(
          liveRegion: true,
          child: message == null
              ? const SizedBox(height: 12)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    message,
                    key: const ValueKey('tavern_entry_message'),
                    style: TextStyle(color: colors.danger),
                  ),
                ),
        ),
        if (progress is EntryUnsure)
          entryControl(
            'retry_button',
            (key) => RealmButton(
              key: key,
              onPressed: () => widget.onSend(_cubit.retry()),
              child: Text(strings.sendAgain),
            ),
          )
        else
          entryControl(
            'send_button',
            (key) => RealmButton(
              key: key,
              onPressed:
                  canChange &&
                      !state.isLoading &&
                      (state.table != null || state.isWithoutTable) &&
                      !needsName &&
                      !cart.isEmpty &&
                      isNoteShort
                  ? () => widget.onSend(_cubit.send())
                  : null,
              child: Text(
                progress is EntrySending
                    ? strings.sending
                    : needsName
                    ? strings.enterName
                    : state.table == null && !state.isWithoutTable
                    ? strings.chooseTable
                    : strings.send,
              ),
            ),
          ),
      ],
    );
  }

  Widget _line(
    OrderEntryStrings strings,
    CartItem item,
    int quantity, {
    required bool canChange,
  }) {
    final name = item.item.name.resolve(strings.name);
    return Padding(
      key: ValueKey('line ${item.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(name, style: context.texts.name),
                if (item.options.isNotEmpty)
                  Text(
                    [
                      for (final option in item.options)
                        option.name.resolve(strings.name),
                    ].join(', '),
                  ),
                Text(
                  strings.price(
                    Money(
                      minorUnits: item.price.minorUnits * quantity,
                      currencyCode: item.price.currencyCode,
                    ),
                  ),
                ),
              ],
            ),
          ),
          entryControl(
            'less_${item.id}',
            (key) => RealmIconButton(
              key: key,
              tooltip: strings.less(name),
              icon: Icon(quantity == 1 ? RealmIcons.delete : RealmIcons.remove),
              onPressed: canChange
                  ? () => _cubit.setQuantity(item, quantity - 1)
                  : null,
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 24),
            child: Semantics(
              liveRegion: true,
              child: Text('$quantity', textAlign: .center),
            ),
          ),
          entryControl(
            'more_${item.id}',
            (key) => RealmIconButton(
              key: key,
              tooltip: strings.more(name),
              icon: const Icon(RealmIcons.add),
              onPressed: canChange && quantity < maxOrderQuantity
                  ? () => _cubit.setQuantity(item, quantity + 1)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
