import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/order_entry_cubit.dart';
import 'entry_control.dart';
import 'entry_menu.dart';
import 'entry_order.dart';
import 'order_entry_strings.dart';

/// Where staff take an order: the menu next to the order, or one after the other
/// on a phone. It closes with the order once the server has it. Needs an
/// [OrderEntryCubit] above it, whose order is open or unsure.
class const OrderEntryPage({super.key}) extends StatefulWidget {
  @override
  State<OrderEntryPage> createState() => _OrderEntryPageState();
}

class _OrderEntryPageState extends State<OrderEntryPage> {
  /// Whether a phone shows the order instead of the menu.
  late bool _showsOrder =
      context.read<OrderEntryCubit>().state.progress is EntryUnsure;

  /// Keeps where it is scrolled to when the width changes.
  final _order = GlobalKey();

  /// Below this, the menu and the order don't fit next to each other.
  static const _twoColumns = 720.0;

  /// Asks before it throws an order away. One that may have arrived stays.
  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final strings = OrderEntryStrings.of(context);
    final OrderEntry(:progress, :cart) = context.read<OrderEntryCubit>().state;
    if (progress is EntrySending) {
      return;
    }
    if (progress is! EntryUnsure && !cart.isEmpty) {
      final isSure = await showRealmDialog<bool>(
        context: context,
        builder: (context) => RealmDialog(
          title: Text(strings.discardTitle),
          content: Text(strings.discardText),
          actions: [
            entryControl(
              'keep_button',
              (key) => RealmButton.quiet(
                key: key,
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings.keep),
              ),
            ),
            entryControl(
              'discard_button',
              (key) => RealmButton(
                key: key,
                onPressed: () => Navigator.pop(context, true),
                child: Text(strings.discard),
              ),
            ),
          ],
        ),
      );
      if (isSure != true) {
        return;
      }
    }
    // The end of the session may have closed it already.
    if (mounted && (route?.isCurrent ?? false)) {
      navigator.pop();
    }
  }

  /// Waits for the answer here, because the width of the window decides whether
  /// the order itself is there at that moment.
  Future<void> _finish(Future<OrderDto?> sending) async {
    // Whoever turns the phone still sees how it goes.
    setState(() => _showsOrder = true);
    final order = await sending;
    if (order == null || !mounted) {
      return;
    }
    final route = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((other) => other == route || other.isFirst)
      ..pop(order);
  }

  @override
  Widget build(BuildContext context) {
    final strings = OrderEntryStrings.of(context);
    final state = context.watch<OrderEntryCubit>().state;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= _twoColumns;
        final showsOrder = isWide || _showsOrder;
        return PopScope<OrderDto>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) {
              return;
            }
            if (!isWide && _showsOrder && state.isHere) {
              setState(() => _showsOrder = false);
            } else {
              unawaited(_leave());
            }
          },
          child: RealmPage(
            topBar: RealmTopBar(
              leading: entryControl(
                'close_button',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: strings.close,
                  icon: const Icon(RealmIcons.close),
                  onPressed: state.progress is EntrySending
                      ? null
                      : () => unawaited(_leave()),
                ),
              ),
              title: Text(switch (state.table) {
                null when state.isWithoutTable => strings.noTable,
                null => strings.title,
                final table => strings.tableName(table.table),
              }),
            ),
            bottomBar: showsOrder || state.cart.isEmpty
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: entryControl(
                        'order_button',
                        (key) => RealmButton(
                          key: key,
                          onPressed: () => setState(() => _showsOrder = true),
                          child: Text(
                            strings.openOrder(state.cart),
                            textAlign: .center,
                          ),
                        ),
                      ),
                    ),
                  ),
            child: SafeArea(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  // Above all that scrolls, so that nobody can miss it.
                  Semantics(
                    liveRegion: true,
                    child: state.isTableGone
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: Text(
                              strings.tableGone,
                              key: const ValueKey('tavern_entry_table_gone'),
                              style: TextStyle(color: context.colors.danger),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: .stretch,
                      children: [
                        if (isWide || !showsOrder)
                          Expanded(
                            child: _menu(state, strings, isWide: isWide),
                          ),
                        if (isWide) const RealmDivider.vertical(space: 1),
                        if (showsOrder)
                          Expanded(
                            child: EntryOrder(
                              key: _order,
                              header: _header(state, strings, isWide: isWide),
                              onSend: (sending) => unawaited(_finish(sending)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _menu(
    OrderEntry state,
    OrderEntryStrings strings, {
    required bool isWide,
  }) => switch (state) {
    OrderEntry(:final menu?) => EntryMenu(
      menu: menu,
      header: isWide ? null : _table(state, strings),
    ),
    OrderEntry(isLoading: true) => Center(
      child: RealmSpinner(semanticsLabel: strings.loading),
    ),
    _ => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          spacing: 16,
          children: [
            Text(strings.failed, textAlign: .center),
            entryControl(
              'menu_retry_button',
              (key) => RealmButton(
                key: key,
                onPressed: () =>
                    unawaited(context.read<OrderEntryCubit>().loadMenu()),
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
    ),
  };

  Widget _header(
    OrderEntry state,
    OrderEntryStrings strings, {
    required bool isWide,
  }) => Column(
    crossAxisAlignment: .stretch,
    spacing: 8,
    children: [
      if (!isWide && state.isHere)
        Align(
          alignment: .centerLeft,
          child: entryControl(
            'back_button',
            (key) => RealmButton.quiet(
              key: key,
              icon: const Icon(RealmIcons.arrowLeft),
              child: Text(strings.back),
              onPressed: () => setState(() => _showsOrder = false),
            ),
          ),
        ),
      _table(state, strings),
    ],
  );

  Widget _table(OrderEntry state, OrderEntryStrings strings) {
    final tables = state.tables ?? const [];
    final chosen = tables
        .where((table) => table.id == state.table?.id)
        .firstOrNull;
    return entryControl(
      'table_field',
      (key) => RealmSelect<_Place>(
        key: key,
        value: chosen == null && !state.isWithoutTable ? null : (table: chosen),
        label: strings.table,
        hint: strings.chooseTable,
        options: [
          RealmOption(value: (table: null), child: Text(strings.noTable)),
          for (final table in tables)
            RealmOption(
              value: (table: table),
              child: Text(strings.tableName(table.table)),
            ),
        ],
        onChanged: state.canChange
            ? (place) {
                final cubit = context.read<OrderEntryCubit>();
                switch (place.table) {
                  case null:
                    cubit.chooseNoTable();
                  case final table:
                    cubit.chooseTable(table);
                }
              }
            : null,
      ),
    );
  }
}

/// Where an order goes: to a table, or to somebody without one.
typedef _Place = ({BillTableDto? table});
