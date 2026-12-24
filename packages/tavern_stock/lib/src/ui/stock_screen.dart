import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/stock_cubit.dart';
import 'count_dialogs.dart';
import 'stock_controls.dart';
import 'stock_item_dialog.dart';
import 'stock_strings.dart';

/// What there is in stock, and what needs attention first. Needs a
/// [StockCubit] above it.
class StockScreen extends StatelessWidget {
  /// Creates the screen.
  const StockScreen({required this.isAdmin, super.key});

  /// Whether to offer what only admins may change.
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    final state = context.watch<StockCubit>().state;
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                _header(context, strings, state),
                const SizedBox(height: 12),
                ...switch (state) {
                  StockLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: strings.loading,
                        ),
                      ),
                    ),
                  ],
                  StockFailure(:final error) => [
                    const SizedBox(height: 32),
                    Text(strings.explain(error), textAlign: .center),
                    const SizedBox(height: 16),
                    Center(
                      child: stockControl(
                        'retry_button',
                        (key) => FilledButton(
                          key: key,
                          onPressed: context.read<StockCubit>().retry,
                          child: Text(strings.retry),
                        ),
                      ),
                    ),
                  ],
                  StockReady(:final stock, :final staleBecause) => [
                    if (staleBecause != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            strings.stale,
                            key: const ValueKey('tavern_stock_stale'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    if (stock.items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          isAdmin ? strings.emptyForAdmin : strings.empty,
                          textAlign: .center,
                        ),
                      ),
                    for (final need in _Need.values)
                      for (final item in stock.items)
                        if (_Need.of(item) == need)
                          _StockCard(
                            key: ValueKey('stock ${item.id}'),
                            item: item,
                            need: need,
                            isAdmin: isAdmin,
                          ),
                  ],
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(
    BuildContext context,
    StockStrings strings,
    StockState state,
  ) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 16,
    runSpacing: 8,
    children: [
      Semantics(
        header: true,
        child: Text(
          strings.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      if (isAdmin && state is StockReady)
        stockControl(
          'add_button',
          (key) => FilledButton.icon(
            key: key,
            icon: const Icon(Icons.add),
            label: Text(strings.add),
            onPressed: () => editStockItem(context, null),
          ),
        ),
    ],
  );
}

/// What staff should do about something, most urgent first.
enum _Need {
  out,
  next,
  more,
  nothing;

  static _Need of(StockItemDto item) => item.level.isOut
      ? out
      : item.needsNext
      ? next
      : item.isLow
      ? more
      : nothing;
}

class _StockCard extends StatelessWidget {
  const _StockCard({
    required this.item,
    required this.need,
    required this.isAdmin,
    super.key,
  });

  final StockItemDto item;
  final _Need need;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    final theme = Theme.of(context);
    final containerMl = item.containerMl;
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              crossAxisAlignment: .start,
              children: [
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: 8,
                      children: [
                        Wrap(
                          alignment: .spaceBetween,
                          crossAxisAlignment: .center,
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(item.name, style: theme.textTheme.titleMedium),
                            if (need != .nothing)
                              _badge(theme.colorScheme, strings),
                          ],
                        ),
                        Text(
                          strings.inStock(item),
                          style: theme.textTheme.titleLarge,
                        ),
                        if (containerMl != null) ...[
                          Text(strings.open(item)),
                          ExcludeSemantics(
                            child: LinearProgressIndicator(
                              value: (item.level.openMl / containerMl).clamp(
                                0,
                                1,
                              ),
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (isAdmin) _menu(context, strings),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (item.isPoured)
                  _button(
                    'open',
                    strings.openNext,
                    () => _openNext(context, strings),
                    isMain: item.needsNext,
                  ),
                _button(
                  'receive',
                  strings.receive,
                  () => showDelivery(context, item),
                ),
                _button('count', strings.count, () => showCount(context, item)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(ColorScheme colors, StockStrings strings) {
    final (text, back, front) = switch (need) {
      .out => (strings.out, colors.errorContainer, colors.onErrorContainer),
      .next => (
        strings.changeIt,
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      _ => (
        strings.low,
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(color: back, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(text, style: TextStyle(color: front)),
      ),
    );
  }

  Widget _menu(BuildContext context, StockStrings strings) => stockControl(
    'menu_${item.id}',
    (key) => PopupMenuButton<VoidCallback>(
      key: key,
      tooltip: '${strings.actions}: ${item.name}',
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        for (final (id, icon, text, run) in [
          (
            'edit',
            Icons.edit_outlined,
            strings.edit,
            () => editStockItem(context, item),
          ),
          (
            'delete',
            Icons.delete_outlined,
            strings.delete,
            () => _delete(context, strings),
          ),
        ])
          PopupMenuItem(
            value: run,
            child: Semantics(
              identifier: 'tavern_stock_$id',
              child: Row(
                key: ValueKey('tavern_stock_$id'),
                spacing: 12,
                children: [Icon(icon), Text(text)],
              ),
            ),
          ),
      ],
    ),
  );

  Future<void> _delete(BuildContext context, StockStrings strings) async {
    final isSure = await confirmStock(
      context,
      title: '${strings.delete}: ${item.name}?',
      text: strings.deleteHint,
      yes: strings.delete,
    );
    if (isSure && context.mounted) {
      await tellIfFailed(context, (stock) => stock.delete(item.id));
    }
  }

  Widget _button(
    String id,
    String label,
    VoidCallback onPressed, {
    bool isMain = false,
  }) => stockControl('${id}_${item.id}', (key) {
    // Every card has the same buttons, so they also say what they are for.
    final text = Text(label, semanticsLabel: '$label: ${item.name}');
    return isMain
        ? FilledButton(key: key, onPressed: onPressed, child: text)
        : OutlinedButton(key: key, onPressed: onPressed, child: text);
  });

  Future<void> _openNext(BuildContext context, StockStrings strings) async {
    // What it says now, also if the numbers change while the question is open.
    final level = item.level;
    if (!item.needsNext) {
      final isSure = await confirmStock(
        context,
        title: strings.openNextTitle,
        text: [
          item.name,
          if (level.openMl > 0)
            '${strings.whatIsLeft} ${strings.aboutLitres(level.openMl)}',
          if (level.inStock <= 0) strings.noneLeft,
        ].join('\n'),
        yes: strings.openNext,
      );
      if (!isSure || !context.mounted) {
        return;
      }
    }
    await tellIfFailed(
      context,
      (stock) => stock.openNext(item.id, inStock: level.inStock),
    );
  }
}
