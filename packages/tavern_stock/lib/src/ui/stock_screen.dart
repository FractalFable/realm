import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/stock_cubit.dart';
import 'count_dialogs.dart';
import 'shopping_list_dialog.dart';
import 'stock_controls.dart';
import 'stock_item_dialog.dart';
import 'stock_strings.dart';

/// What there is in stock, and what needs attention first. Needs a
/// [StockCubit] above it.
class StockScreen extends StatelessWidget {
  /// Creates the screen.
  const StockScreen({
    required this.isAdmin,
    required this.venueName,
    required this.onPrint,
    super.key,
  });

  /// Whether to offer what only admins may change.
  final bool isAdmin;

  /// The name on a printed shopping list.
  final String venueName;

  /// Prints a page, or returns `false` if the browser does not allow it.
  final bool Function(String html) onPrint;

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
                        child: RealmSpinner(semanticsLabel: strings.loading),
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
                        (key) => RealmButton(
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
                            style: TextStyle(color: context.colors.danger),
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
        child: Text(strings.title, style: context.texts.heading),
      ),
      if (state case StockReady(:final stock))
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (stock.items.isNotEmpty)
              stockControl(
                'shopping_button',
                (key) => RealmButton.outline(
                  key: key,
                  icon: const Icon(RealmIcons.listChecks),
                  onPressed: () => showShoppingLists(
                    context,
                    venueName: venueName,
                    onPrint: onPrint,
                  ),
                  child: Text(
                    strings.shoppingListOf(
                      stock.items.where((item) => item.isLow).length,
                    ),
                  ),
                ),
              ),
            if (isAdmin)
              stockControl(
                'add_button',
                (key) => RealmButton(
                  key: key,
                  icon: const Icon(RealmIcons.add),
                  child: Text(strings.add),
                  onPressed: () => editStockItem(context, null),
                ),
              ),
          ],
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
    final containerMl = item.containerMl;
    return RealmCard(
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
                            Text(item.name, style: context.texts.name),
                            if (need != .nothing)
                              _badge(context.colors, strings),
                          ],
                        ),
                        Text(
                          strings.inStock(item),
                          style: context.texts.figure,
                        ),
                        if (containerMl != null) ...[
                          Text(strings.open(item)),
                          ExcludeSemantics(
                            child: RealmProgressBar(
                              value: (item.level.openMl / containerMl).clamp(
                                0,
                                1,
                              ),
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

  Widget _badge(RealmColors colors, StockStrings strings) {
    final (text, back, front) = switch (need) {
      .out => (strings.out, colors.dangerSoft, colors.onDangerSoft),
      .next => (strings.changeIt, colors.brandSoft, colors.onBrandSoft),
      _ => (strings.low, colors.leafSoft, colors.onLeafSoft),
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
    (key) => RealmMenuButton<VoidCallback>(
      key: key,
      tooltip: '${strings.actions}: ${item.name}',
      onSelected: (run) => run(),
      options: [
        for (final (id, icon, text, run) in [
          (
            'edit',
            RealmIcons.edit,
            strings.edit,
            () => editStockItem(context, item),
          ),
          (
            'delete',
            RealmIcons.delete,
            strings.delete,
            () => _delete(context, strings),
          ),
        ])
          RealmOption(
            key: ValueKey('tavern_stock_$id'),
            value: run,
            identifier: 'tavern_stock_$id',
            icon: Icon(icon),
            child: Text(text),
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
        ? RealmButton(key: key, onPressed: onPressed, child: text)
        : RealmButton.outline(key: key, onPressed: onPressed, child: text);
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
