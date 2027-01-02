import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'market_comparison.dart';

/// Such as "33.35 €".
String _euros(int cents) => '${(cents / 100).toStringAsFixed(2)} €';

/// The name of the card in [row], with its number and version.
String _nameOf(MarketRow row, CardCatalog catalog) => [
  switch (row.cardId) {
    final id? => catalog[id]?.nameWithId ?? id,
    null => 'Unknown card',
  },
  if (row.version case final version?) '(V.$version)',
].join(' ');

/// An order, or a wants list with what to change in it.
class const MarketGroupCard({
  /// Tells its controls from those of others.
  required final String name,
  required final String title,
  required final MarketGroup group,
  required final CardCatalog catalog,

  /// What becomes of each want, or `null` for an order.
  required final Map<RowPlace, WantResult>? results,

  /// Opens a row, or a new one.
  required final ValueChanged<PlacedRow?> onEdit,
  required final VoidCallback onRemove,

  /// Lets the list get the ordered cards earlier, if it is not the first.
  required final VoidCallback? onMoveUp,
  super.key,
}) extends StatefulWidget {
  @override
  State<MarketGroupCard> createState() => _MarketGroupCardState();
}

class _MarketGroupCardState extends State<MarketGroupCard> {
  /// Whether the rows that need nothing are shown, too.
  bool _isOpen = false;

  String _key(String part) => 'corsair_market_${widget.name}_$part';

  @override
  Widget build(BuildContext context) {
    final MarketGroupCard(:group, :results, :catalog) = widget;
    final texts = context.texts;
    final unclear = group.unclear;
    final gone = <PlacedRow>[];
    final lower = <PlacedRow>[];
    final rest = <PlacedRow>[];
    for (final placed in group.rows) {
      final result = results?[placed.place];
      (switch (result) {
        null => rest,
        _ when result.left == 0 => gone,
        _ when result.left < result.wanted => lower,
        _ => rest,
      }).add(placed);
    }
    final left = group.rows.fold(0, (sum, placed) => sum + _leftOf(placed));
    return RealmCard(
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              Expanded(
                child: IconHeading(
                  icon: results == null
                      ? RealmIcons.checkSquare
                      : RealmIcons.listChecks,
                  title: widget.title,
                ),
              ),
              if (widget.onMoveUp case final onMoveUp?)
                _iconButton(
                  'up',
                  'Give ${widget.title} the ordered cards earlier',
                  RealmIcons.arrowUp,
                  onMoveUp,
                ),
              _iconButton(
                'remove',
                'Remove ${widget.title}',
                RealmIcons.delete,
                widget.onRemove,
              ),
            ],
          ),
          Text(
            results == null
                ? '${counted(group.copies, 'card')}, ${_euros(group.cents)}'
                : '$left of ${counted(group.copies, 'card')} still to buy',
            key: ValueKey(_key('total')),
            style: texts.body,
          ),
          ..._checks(context),
          if (unclear.isNotEmpty)
            _section(
              'Please Check',
              'These were hard to read. Compare them with your screenshot.',
              unclear,
            ),
          if (gone.isNotEmpty)
            _section('Delete', 'You need no more of these.', gone),
          if (lower.isNotEmpty)
            _section(
              'Lower the Number',
              'Set each one to the last number.',
              lower,
            ),
          if (results != null && gone.isEmpty && lower.isEmpty)
            const Text('Nothing on this list is ordered yet.'),
          if (_isOpen && rest.isNotEmpty)
            _section(
              results == null ? 'Ordered Cards' : 'Leave as It Is',
              null,
              rest,
            ),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              if (rest.isNotEmpty)
                NamedButton(
                  name: _key('more'),
                  label: _isOpen
                      ? 'Show Less'
                      : results == null
                      ? 'Show ${counted(rest.length, 'Row')}'
                      : 'Show ${rest.length} That Stay',
                  kind: RealmButton.quiet,
                  onPressed: () => setState(() => _isOpen = !_isOpen),
                  icon: _isOpen ? RealmIcons.chevronUp : RealmIcons.chevronDown,
                ),
              NamedButton(
                name: _key('add'),
                label: 'Add a Missing Card',
                kind: RealmButton.quiet,
                onPressed: () => widget.onEdit(null),
                icon: RealmIcons.add,
              ),
              if (_leftCopies.isNotEmpty)
                NamedButton(
                  name: _key('copy'),
                  label: 'Copy What Is Left',
                  kind: RealmButton.quiet,
                  onPressed: () => unawaited(
                    copyCards(context, catalog, _leftCopies, done: _copied),
                  ),
                  icon: RealmIcons.copy,
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// How many of a want are still to buy. Of an unknown card, all are.
  int _leftOf(PlacedRow placed) => switch (widget.results) {
    null => 0,
    final results => results[placed.place]?.left ?? placed.row.copies,
  };

  /// What the copied text lacks, because a list cannot say it.
  String get _copied {
    final rows = [for (final placed in widget.group.rows) placed.row];
    final open = widget.group.rows.where((placed) => _leftOf(placed) > 0);
    return [
      'Copied. Paste it into a new list on Cardmarket.',
      if (open.any((placed) => placed.row.version != null))
        'It takes any version, so choose the versions there again.',
      if (open.any((placed) => placed.row.cardId == null))
        'The unknown cards are not in it.',
      if (rows.any((row) => row.cardId != null && row.copies == 0))
        'The cards without a number are not in it.',
    ].join(' ');
  }

  Map<String, int> get _leftCopies {
    final copies = <String, int>{};
    for (final placed in widget.group.rows) {
      final left = _leftOf(placed);
      if (placed.row.cardId case final id? when left > 0) {
        copies[id] = (copies[id] ?? 0) + left;
      }
    }
    return copies;
  }

  /// Whether what was read is what Cardmarket says.
  Iterable<Widget> _checks(BuildContext context) sync* {
    final group = widget.group;
    final what = group.kind == .order ? 'order' : 'list';
    final cards = group.missingCopies;
    final rows = group.missingRows;
    final problem = !group.isCounted
        ? 'The top of this $what is not in the screenshot, so nothing says '
              'whether a card is missing. Compare the number of cards.'
        : cards > 0
        ? 'Cardmarket says ${group.statedCopies} cards, so $cards '
              '${cards == 1 ? 'is' : 'are'} missing. Is there another '
              'screenshot of this $what?'
        : cards < 0
        ? 'Cardmarket says ${group.statedCopies} cards, so ${-cards} '
              '${cards == -1 ? 'is' : 'are'} too many.'
        : rows != 0
        ? 'Cardmarket says ${group.statedRows} rows, but there are '
              '${group.rows.length}.'
        : group.isPriceWrong
        ? 'Cardmarket says ${_euros(group.statedCents!)}. Compare the cards '
              'and numbers with your screenshot.'
        : null;
    if (problem == null && group.unclear.isNotEmpty) return;
    yield Align(
      alignment: .centerLeft,
      child: RealmTag(
        key: ValueKey(_key(problem == null ? 'sure' : 'problem')),
        tone: problem == null ? .good : .attention,
        icon: Icon(
          problem == null ? RealmIcons.checkCircle : RealmIcons.warningCircle,
        ),
        child: Text(problem ?? 'Everything fits what Cardmarket says'),
      ),
    );
  }

  Widget _iconButton(
    String part,
    String tooltip,
    IconData icon,
    VoidCallback onPressed,
  ) => named(
    _key(part),
    (key) => RealmIconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
    ),
  );

  Widget _section(String title, String? hint, List<PlacedRow> rows) => Column(
    crossAxisAlignment: .stretch,
    children: [
      Semantics(
        header: true,
        child: Text('$title (${rows.length})', style: context.texts.name),
      ),
      if (hint != null) Text(hint, style: context.texts.small),
      for (final placed in rows) ...[
        const RealmDivider(space: 1),
        _Row(
          // A card can stand under "Please Check" and in another part.
          key: ValueKey((title, placed.place)),
          name:
              '${_key(title.split(' ').first.toLowerCase())}_'
              '${placed.place.shot}_${placed.place.index}',
          row: placed.row,
          catalog: widget.catalog,
          result: widget.results?[placed.place],
          isUnclear: title == 'Please Check',
          onEdit: () => widget.onEdit(placed),
        ),
      ],
    ],
  );
}

class const _Row({
  required final String name,
  required final MarketRow row,
  required final CardCatalog catalog,
  required final WantResult? result,
  required final bool isUnclear,
  required final VoidCallback onEdit,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final what = _nameOf(row, catalog);
    final MarketRow(:copies, :doubts) = row;
    final detail = isUnclear
        ? [
            if (doubts.contains(MarketDoubt.card)) 'Is it this card?',
            if (doubts.contains(MarketDoubt.version)) 'Is it this version?',
            if (doubts.contains(MarketDoubt.copies)) 'How many?',
          ].join(' ')
        : [
            if (result case WantResult(:final ordered) when ordered > 0)
              '$ordered ordered',
            if (result case WantResult(:final elsewhere) when elsewhere > 0)
              '$elsewhere on another list',
            if (result == null)
              if (row.cents case final cents?) _euros(cents),
          ].join(', ');
    final (number, spoken) = switch (result) {
      WantResult(:final wanted, :final left)
          when !isUnclear && left < wanted && left > 0 =>
        ('$wanted → $left', 'from $wanted to $left'),
      _ => ('$copies×', counted(copies, 'copy', 'copies')),
    };
    return Row(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 56 * MediaQuery.textScalerOf(context).scale(1),
          ),
          child: Text(number, semanticsLabel: spoken, style: texts.name),
        ),
        Expanded(
          child: RealmSelectionArea(
            child: CardMention(
              card: switch (row.cardId) {
                final id? => catalog[id],
                null => null,
              },
              child: Padding(
                padding: const .symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(what, style: texts.body),
                    if (detail.isNotEmpty) Text(detail, style: texts.small),
                  ],
                ),
              ),
            ),
          ),
        ),
        named(
          '${name}_edit',
          (key) => RealmIconButton(
            key: key,
            tooltip: 'Correct $what',
            onPressed: onEdit,
            icon: const Icon(RealmIcons.edit),
          ),
        ),
      ],
    );
  }
}

/// What is ordered, but on no list.
class const UnusedCards({
  required final Map<String, int> copies,
  required final CardCatalog catalog,
  super.key,
}) extends StatefulWidget {
  @override
  State<UnusedCards> createState() => _UnusedCardsState();
}

class _UnusedCardsState extends State<UnusedCards> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final UnusedCards(:copies, :catalog) = widget;
    final total = copies.values.fold(0, (sum, count) => sum + count);
    return RealmCard(
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          const IconHeading(icon: RealmIcons.info, title: 'Left Over'),
          Text(
            '${counted(total, 'ordered card')} ${total == 1 ? 'is' : 'are'} on '
            'none of these lists.',
            key: const ValueKey('corsair_market_unused_total'),
          ),
          if (_isOpen)
            RealmSelectionArea(
              child: Text(
                [
                  for (final MapEntry(key: id, value: count) in copies.entries)
                    '$count× ${catalog[id]?.nameWithId ?? id}',
                ].join('\n'),
              ),
            ),
          Align(
            alignment: .centerLeft,
            child: NamedButton(
              name: 'corsair_market_unused_more',
              label: _isOpen ? 'Show Less' : 'Show Them',
              kind: RealmButton.quiet,
              onPressed: () => setState(() => _isOpen = !_isOpen),
              icon: _isOpen ? RealmIcons.chevronUp : RealmIcons.chevronDown,
            ),
          ),
        ],
      ),
    );
  }
}
