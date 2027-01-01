import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import '../deck_left.dart';
import 'card_art.dart';
import 'card_preview.dart';
import 'card_sort.dart';
import 'card_tile.dart';
import 'deck_filters.dart';
import 'table_dialogs.dart';

/// Opens the whole deck of the side at the bottom of [table]. `null` where the
/// viewer may not see it, or where it is not known.
VoidCallback? deckOpener(BuildContext context, TableActive table) {
  final cubit = context.read<TableCubit>();
  final deck = cubit.deckSeenOn(table);
  if (deck == null) return null;
  return () {
    final art = CardArtScope.maybeOf(context);
    unawaited(
      showRealmDialog<void>(
        context: context,
        // A dialog is not below the table, and so not below what the table has.
        builder: (_) => CardArtScope(
          builder: art,
          child: CardPreviewHost(
            child: _DeckDialog(
              cubit: cubit,
              opened: table,
              deck: deck,
              artBuilder: art,
            ),
          ),
        ),
      ),
    );
  };
}

class const _DeckDialog({
  required final TableCubit cubit,

  /// The table when the player opened the deck.
  required final TableActive opened,
  required final DeckList deck,
  required final CardArtBuilder? artBuilder,
}) extends StatefulWidget {
  @override
  State<_DeckDialog> createState() => _DeckDialogState();
}

class _DeckDialogState extends State<_DeckDialog> {
  static const _sorts = [CardSort.cost, CardSort.counter, CardSort.type];

  /// `null` for those that joined the deck last.
  CardSort? _sort = .cost;
  DeckFilter _filter = const {};

  /// Whether the player has asked for the filters. Large pages always have them,
  /// and smaller ones need their room for the cards.
  bool _wantsFilters = false;
  late TableActive _table = widget.opened;

  /// The match goes on while the deck is open. If the table turns to the other
  /// side meanwhile, this stays the deck of the same one.
  bool _isSameSide(TableState state) =>
      state is TableActive &&
      state.bottomSeat == _table.bottomSeat &&
      state.bottomBoard.visibleHand != null &&
      state.projectedState.matchId == _table.projectedState.matchId;

  @override
  Widget build(BuildContext context) => BlocListener<TableCubit, TableState>(
    bloc: widget.cubit,
    listenWhen: (_, state) => _isSameSide(state),
    listener: (_, state) => setState(() => _table = state as TableActive),
    child: _dialog(context),
  );

  Widget _dialog(BuildContext context) {
    final deck = widget.deck;
    final catalog = widget.cubit.catalog;
    final words = catalog.words;
    final texts = context.texts;
    final left = cardsLeft(deck, _table.projectedState, _table.bottomSeat);
    final rows = <String, DeckRow>{};
    for (final DeckEntry(:cardId, :count, :joined) in deck.mainDeck) {
      if (catalog[cardId] case final card?) {
        rows[cardId] = (
          card: card,
          copies: count + (rows[cardId]?.copies ?? 0),
          left: left[cardId] ?? 0,
          joined: joined,
        );
      }
    }
    final grows = rows.values.any((row) => row.joined != null);
    final cards = _inOrder(rows);
    final shown = [
      for (final row in cards)
        if (passes(_filter, row)) row,
    ];
    final isFiltered = _filter.values.any((chosen) => chosen.isNotEmpty);
    final copiesShown = shown.fold(0, (sum, row) => sum + row.copies);
    final leader = catalog[deck.leaderId];
    final allLeft = left.values.fold(0, (sum, count) => sum + count);
    final page = MediaQuery.sizeOf(context);
    final isWide = page.width >= 700;
    final isRoomy = isWide && page.height >= 700;
    return RealmDialog(
      key: const ValueKey('corsair_deck_dialog'),
      // Seven cards in a row, if the window has the room.
      maxWidth: isWide ? 1210 : 560,
      title: Text(
        '${_table.ownerOf(_table.bottomSeat)} deck '
        '(${deck.mainDeckCount} cards)',
      ),
      content: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 10,
        children: [
          Text(
            '$allLeft of ${deck.mainDeckCount} are still in the deck or face '
            'down in ${words.life}.',
            key: const ValueKey('corsair_deck_left'),
            style: texts.small,
          ),
          Wrap(
            runSpacing: 6,
            crossAxisAlignment: .center,
            children: [
              Padding(
                padding: const .only(right: 6),
                child: Text('Sort by', style: texts.small),
              ),
              for (final sort in [..._sorts, if (grows) null])
                Padding(
                  padding: const .only(right: 6),
                  child: Semantics(
                    identifier: 'corsair_deck_sort_${sort?.name ?? 'newest'}',
                    child: RealmChip(
                      key: ValueKey(
                        'corsair_deck_sort_${sort?.name ?? 'newest'}',
                      ),
                      selected: sort == _sort,
                      onSelected: (_) => setState(() => _sort = sort),
                      child: Text(
                        sort?.labelIn(words, unsorted: '') ?? 'Newest',
                      ),
                    ),
                  ),
                ),
              if (!isRoomy)
                Semantics(
                  identifier: 'corsair_deck_filters',
                  child: RealmChip(
                    key: const ValueKey('corsair_deck_filters'),
                    selected: _wantsFilters,
                    onSelected: (wants) =>
                        setState(() => _wantsFilters = wants),
                    icon: const Icon(RealmIcons.sliders),
                    child: const Text('Filters'),
                  ),
                ),
            ],
          ),
          if (isRoomy || _wantsFilters)
            DeckFilters(
              rows: cards,
              words: words,
              filter: _filter,
              onChanged: (filter) => setState(() => _filter = filter),
            ),
          if (isFiltered)
            Wrap(
              spacing: 10,
              crossAxisAlignment: .center,
              children: [
                Text(
                  'Showing $copiesShown of ${deck.mainDeckCount} cards.',
                  key: const ValueKey('corsair_deck_shown'),
                  style: texts.small,
                ),
                Semantics(
                  identifier: 'corsair_deck_clear_filters',
                  child: RealmButton.quiet(
                    key: const ValueKey('corsair_deck_clear_filters'),
                    onPressed: () => setState(() => _filter = const {}),
                    child: const Text('Show all'),
                  ),
                ),
              ],
            ),
          Wrap(
            runSpacing: 10,
            children: [
              if (leader != null && !isFiltered)
                _card(leader, words.leader, words, isWide: isWide),
              for (final row in shown)
                _card(
                  row.card,
                  '${row.left} of ${row.copies} left',
                  words,
                  isWide: isWide,
                  isGone: row.left == 0,
                ),
            ],
          ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_deck_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_deck_close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  }

  List<DeckRow> _inOrder(Map<String, DeckRow> rows) {
    if (_sort case final sort?) {
      return [
        for (final card in sort.apply([
          for (final id in rows.keys) CardInstance(instanceId: id, cardId: id),
        ], widget.cubit.catalog))
          rows[card.cardId]!,
      ];
    }
    // The deck has its cards in the order in which their first copies came.
    final indexed = rows.values.indexed.toList()
      ..sort((a, b) {
        final byMatch = (b.$2.joined ?? 0).compareTo(a.$2.joined ?? 0);
        return byMatch != 0 ? byMatch : b.$1.compareTo(a.$1);
      });
    return [for (final (_, row) in indexed) row];
  }

  Widget _card(
    CardDefinition card,
    String caption,
    GameWords words, {
    required bool isWide,
    bool isGone = false,
  }) {
    final width = isWide ? 156.0 : 92.0;
    return Padding(
      key: ValueKey('corsair_deck_card_${card.id}'),
      padding: const .only(right: 8),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: .min,
          spacing: 2,
          children: [
            Opacity(
              opacity: isGone ? 0.4 : 1,
              child: PreviewOnHover(
                card: PreviewedCard(definition: card, words: words),
                child: BoardCardTile(
                  definition: card,
                  words: words,
                  width: width,
                  artBuilder: widget.artBuilder,
                  onTap: () => unawaited(
                    showCardInspectorDialog(
                      context,
                      definition: card,
                      words: words,
                      artBuilder: widget.artBuilder,
                    ),
                  ),
                ),
              ),
            ),
            // Many cards have the same name.
            Text(
              card.id,
              textAlign: .center,
              style: context.texts.tiny.copyWith(color: context.colors.inkSoft),
            ),
            Text(
              caption,
              textAlign: .center,
              style: context.texts.small.copyWith(
                fontWeight: .w700,
                color: isGone ? context.colors.inkSoft : context.colors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
