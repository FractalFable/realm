import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/card_lists_cubit.dart';
import '../cubit/card_lists_state.dart';
import 'copies_stepper.dart';
import 'lists_notice.dart';
import 'paste_cards_dialog.dart';
import 'price_texts.dart';

/// One of the player's lists.
enum _ListKind {
  want('want', 'Want', 'want list'),
  buy('buy', 'Buy', 'buy list'),
  owned('owned', 'Owned', 'list of owned cards');

  const _ListKind(this.key, this.label, this.name);

  final String key;
  final String label;
  final String name;

  int of(CardCounts counts) => switch (this) {
    want => counts.wanted,
    buy => counts.toBuy,
    owned => counts.owned,
  };

  Future<void> step(CardListsCubit cubit, String cardId, int copies) =>
      switch (this) {
        want => cubit.step(cardId, wanted: copies),
        buy => cubit.step(cardId, toBuy: copies),
        owned => cubit.step(cardId, owned: copies),
      };

  String get what => switch (this) {
    want => 'copies wanted',
    buy => 'copies to buy',
    owned => 'copies owned',
  };
}

typedef _Entry = ({String cardId, CardDefinition? card, int copies});

/// The cards that the player wants, plans to buy, and owns, each in a list.
///
/// Expects a [CardListsCubit] above it in the widget tree.
class CardListsScreen extends StatefulWidget {
  /// Creates the lists, with the names of cards from [catalog].
  const CardListsScreen({
    required this.catalog,
    required this.onOpenCatalog,
    this.onCompareOrders,
    super.key,
  });

  /// Knows the cards. The lists can also have others, from packs that are not
  /// loaded now.
  final CardCatalog catalog;

  /// Leads back to the cards.
  final VoidCallback onOpenCatalog;

  /// Leads to where orders on Cardmarket are taken off the wants lists there.
  final VoidCallback? onCompareOrders;

  @override
  State<CardListsScreen> createState() => _CardListsScreenState();
}

class _CardListsScreenState extends State<CardListsScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(context.read<CardListsCubit>().refresh());
  }

  @override
  Widget build(BuildContext context) => CardMentionPage(
    child: Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const .fromLTRB(4, 4, 16, 0),
          child: Row(
            children: [
              Semantics(
                identifier: 'corsair_lists_back',
                child: RealmIconButton(
                  key: const ValueKey('corsair_lists_back'),
                  tooltip: 'Back to the catalog',
                  onPressed: widget.onOpenCatalog,
                  icon: const Icon(RealmIcons.arrowLeft),
                ),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('My Lists', style: context.texts.heading),
                ),
              ),
            ],
          ),
        ),
        if (widget.onCompareOrders case final onCompareOrders?)
          Padding(
            padding: const .symmetric(horizontal: 8),
            child: Align(
              alignment: .centerLeft,
              child: NamedButton(
                name: 'corsair_lists_compare_orders',
                kind: RealmButton.quiet,
                onPressed: onCompareOrders,
                icon: RealmIcons.images,
                label: 'Orders and Wants Lists',
              ),
            ),
          ),
        Expanded(
          child: BlocBuilder<CardListsCubit, CardListsState>(
            builder: (context, state) => switch (state) {
              CardListsLoading() => const Center(
                child: RealmSpinner(semanticsLabel: 'Loading your lists'),
              ),
              CardListsFailure(:final message) => _Failure(message: message),
              CardListsReady() => RealmTabs(
                tabs: [for (final kind in _ListKind.values) _tab(kind, state)],
              ),
            },
          ),
        ),
      ],
    ),
  );

  RealmTab _tab(_ListKind kind, CardListsReady state) {
    final entries = <_Entry>[
      for (final MapEntry(key: cardId, value: counts)
          in state.lists.counts.entries)
        if (kind.of(counts) case final copies when copies > 0)
          (cardId: cardId, card: widget.catalog[cardId], copies: copies),
    ]..sort((a, b) => a.cardId.compareTo(b.cardId));
    final total = entries.fold(0, (sum, entry) => sum + entry.copies);
    return RealmTab(
      key: ValueKey('corsair_lists_tab_${kind.key}'),
      identifier: 'corsair_lists_tab_${kind.key}',
      label: total == 0 ? kind.label : '${kind.label} ($total)',
      child: _CardList(
        kind: kind,
        entries: entries,
        total: total,
        state: state,
        catalog: widget.catalog,
        onOpenCatalog: widget.onOpenCatalog,
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const .all(24),
      child: Column(
        spacing: 12,
        children: [
          Text('Could not load your lists.', style: context.texts.name),
          Text(message, textAlign: .center),
          NamedButton(
            name: 'corsair_lists_retry',
            kind: RealmButton.new,
            onPressed: () => unawaited(context.read<CardListsCubit>().load()),
            label: 'Try Again',
          ),
        ],
      ),
    ),
  );
}

class _CardList extends StatelessWidget {
  const _CardList({
    required this.kind,
    required this.entries,
    required this.total,
    required this.state,
    required this.catalog,
    required this.onOpenCatalog,
  });

  final _ListKind kind;
  final List<_Entry> entries;
  final int total;
  final CardListsReady state;
  final CardCatalog catalog;
  final VoidCallback onOpenCatalog;

  Map<String, int> get _copies => {
    for (final entry in entries) entry.cardId: entry.copies,
  };

  Future<void> _copy(BuildContext context) => copyCards(
    context,
    catalog,
    _copies,
    done: kind == .owned ? 'Copied your ${kind.name}.' : pasteIntoCardmarket,
  );

  Future<void> _clear(BuildContext context) async {
    final cubit = context.read<CardListsCubit>();
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        title: Text('Clear your ${kind.name}?'),
        content: Text(
          'This takes ${counted(entries.length, 'card')} off the list. The cards you '
          'own stay as they are.',
        ),
        actions: [
          Semantics(
            identifier: 'corsair_lists_clear_cancel',
            child: RealmButton.quiet(
              key: const ValueKey('corsair_lists_clear_cancel'),
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
          ),
          NamedButton(
            name: 'corsair_lists_clear_confirm',
            kind: RealmButton.danger,
            onPressed: () => Navigator.of(context).pop(true),
            label: 'Clear',
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      await (kind == .buy ? cubit.clearBuyList() : cubit.clearWantList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasClear = kind != .owned;
    final prices = catalog.manifest.prices;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: CustomScrollView(
          key: ValueKey('corsair_lists_scroll_${kind.key}'),
          slivers: [
            SliverPadding(
              padding: const .fromLTRB(16, 12, 16, 0),
              sliver: SliverToBoxAdapter(child: ListsNotice(state: state)),
            ),
            if (entries.isEmpty)
              SliverPadding(
                padding: const .all(24),
                sliver: SliverToBoxAdapter(child: _empty(context)),
              )
            else ...[
              SliverPadding(
                padding: const .fromLTRB(16, 4, 16, 4),
                sliver: SliverToBoxAdapter(
                  child: Wrap(
                    alignment: .spaceBetween,
                    crossAxisAlignment: .center,
                    spacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            [
                              if (total == 1)
                                '1 copy of 1 card'
                              else
                                '$total copies of ${counted(entries.length, 'card')}',
                              if (prices case final prices?)
                                priceTotalText(prices, _copies),
                            ].join(' • '),
                            key: ValueKey('corsair_lists_total_${kind.key}'),
                            style: context.texts.body,
                          ),
                          if (prices case final prices?)
                            Text(prices.source, style: context.texts.small),
                        ],
                      ),
                      Wrap(
                        children: [
                          NamedButton(
                            name: 'corsair_lists_copy_${kind.key}',
                            kind: RealmButton.quiet,
                            onPressed: () => unawaited(_copy(context)),
                            icon: RealmIcons.copy,
                            label: kind == .owned
                                ? 'Copy as Text'
                                : 'Copy for Cardmarket',
                          ),
                          if (kind == .owned)
                            _PasteButton(catalog: catalog, isMain: false),
                          if (hasClear)
                            Semantics(
                              identifier: 'corsair_lists_clear_${kind.key}',
                              child: RealmButton.quiet(
                                key: ValueKey(
                                  'corsair_lists_clear_${kind.key}',
                                ),
                                onPressed: () => unawaited(_clear(context)),
                                icon: const Icon(RealmIcons.delete),
                                child: const Text('Clear'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const .fromLTRB(16, 0, 16, 24),
                sliver: SliverList.separated(
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => const RealmDivider(space: 1),
                  itemBuilder: (context, index) => _CardRow(
                    key: ValueKey(
                      'corsair_lists_${kind.key}_${entries[index].cardId}',
                    ),
                    kind: kind,
                    entry: entries[index],
                    prices: prices,
                    counts: state.lists[entries[index].cardId],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) => Column(
    key: ValueKey('corsair_lists_empty_${kind.key}'),
    spacing: 12,
    children: [
      Text(
        switch (kind) {
          .want => 'You want no cards yet.',
          .buy => 'There is nothing to buy.',
          .owned => 'You have not entered any cards you own.',
        },
        style: context.texts.name,
        textAlign: .center,
      ),
      Text(switch (kind) {
        .owned =>
          'Paste a list of all your cards, or open a card in the catalog and '
              'set how many you own. Then your decks can tell which cards are '
              'missing.',
        .want || .buy =>
          'Open a card in the catalog to add it, or choose "Missing Cards" '
              'in the menu of a deck to add all that you lack for it.',
      }, textAlign: .center),
      if (kind == .owned) _PasteButton(catalog: catalog, isMain: true),
      NamedButton(
        name: 'corsair_lists_open_catalog_${kind.key}',
        kind: RealmButton.soft,
        onPressed: onOpenCatalog,
        label: 'Open Catalog',
      ),
    ],
  );
}

/// Opens the dialog for many cards at once.
class _PasteButton extends StatelessWidget {
  const _PasteButton({required this.catalog, required this.isMain});

  final CardCatalog catalog;
  final bool isMain;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_lists_paste',
    child: (isMain ? RealmButton.new : RealmButton.quiet)(
      key: const ValueKey('corsair_lists_paste'),
      onPressed: () =>
          unawaited(showPasteCardsDialog(context, catalog: catalog)),
      icon: const Icon(RealmIcons.plusSquare),
      child: const Text('Paste a List'),
    ),
  );
}

class _CardRow extends StatelessWidget {
  const _CardRow({
    required this.kind,
    required this.entry,
    required this.prices,
    required this.counts,
    super.key,
  });

  final _ListKind kind;
  final _Entry entry;
  final CardPrices? prices;
  final CardCounts counts;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CardListsCubit>();
    final texts = context.texts;
    final (:cardId, :card, :copies) = entry;
    final name = card?.name ?? cardId;
    final what = card?.nameWithId ?? cardId;

    Widget button(String action, String label, VoidCallback onPressed) =>
        NamedButton(
          name: 'corsair_lists_${action}_${kind.key}_$cardId',
          kind: RealmButton.quiet,
          onPressed: onPressed,
          label: label,
          semanticsLabel: '$label, $what',
        );
    void got(int n) => unawaited(
      kind == .buy
          ? cubit.gotFromBuyList(cardId, n)
          : cubit.gotFromWantList(cardId, n),
    );

    final title = RealmSelectionArea(
      child: CardMention(
        card: card,
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text(name, style: texts.name),
            Text(
              [
                if (card == null) 'Not in the cards loaded now' else cardId,
                if (prices case final prices?)
                  if (prices.centsOf(cardId) case final cents?)
                    '${prices.format(cents)}${copies > 1 ? ' each' : ''}',
                if (kind != .owned && counts.owned > 0)
                  'you own ${counts.owned}',
                if (kind != .buy && counts.toBuy > 0) '${counts.toBuy} to buy',
              ].join(' • '),
              style: texts.small,
            ),
          ],
        ),
      ),
    );
    final actions = Wrap(
      alignment: .end,
      crossAxisAlignment: .center,
      children: [
        if (kind == .want)
          button(
            'buy',
            'To Buy List',
            () => unawaited(cubit.moveToBuyList(cardId, copies)),
          ),
        if (kind != .owned) ...[
          button('got_one', copies == 1 ? 'Got It' : 'Got 1', () => got(1)),
          if (copies > 1)
            button('got_all', 'Got All $copies', () => got(copies)),
        ],
        CopiesStepper(
          name: 'corsair_lists_${kind.key}_$cardId',
          what: '${kind.what} of $what',
          copies: copies,
          onStep: (n) => unawaited(kind.step(cubit, cardId, n)),
        ),
      ],
    );

    return Padding(
      padding: const .symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth <
                640 * MediaQuery.textScalerOf(context).scale(1)
            ? Column(crossAxisAlignment: .stretch, children: [title, actions])
            : Row(
                spacing: 12,
                children: [
                  Expanded(child: title),
                  actions,
                ],
              ),
      ),
    );
  }
}
