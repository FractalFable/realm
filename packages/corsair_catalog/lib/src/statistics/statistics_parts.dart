import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_frame.dart';

/// One line of a [StatisticsSection].
@immutable
class const StatisticsRow({
  /// Tells it apart from the others of its section, also in tests.
  required final String name,
  required final String label,

  /// What stands at the end, such as how many cards it is about.
  required final String value,

  /// The length of its bar, from 0 to 1, or `null` for none.
  final double? share,

  /// Marks it with the color of a card.
  final CardColor? color,
  final VoidCallback? onPressed,
});

/// A card with one list of numbers. A long one shows its first [limit] lines
/// until the player asks for the rest.
class StatisticsSection extends StatefulWidget {
  /// Creates a section.
  const StatisticsSection({
    required this.name,
    required this.icon,
    required this.title,
    required this.rows,
    super.key,
    this.hint,
    this.limit = 12,
  });

  /// The start of all keys and identifiers in it.
  final String name;
  final IconData icon;
  final String title;

  /// How to read the numbers.
  final String? hint;
  final List<StatisticsRow> rows;
  final int limit;

  @override
  State<StatisticsSection> createState() => _StatisticsSectionState();
}

class _StatisticsSectionState extends State<StatisticsSection> {
  bool _showsAll = false;

  @override
  Widget build(BuildContext context) {
    final StatisticsSection(:name, :rows, :limit) = widget;
    final texts = context.texts;
    // One more line takes no more room than the button would.
    final isLong = rows.length > limit + 1;
    return RealmCard(
      padding: const .symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Icon(widget.icon, size: 20, color: context.colors.brand),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(widget.title, style: texts.name),
                      ),
                    ),
                  ],
                ),
                if (widget.hint case final hint?)
                  Text(hint, style: texts.small),
              ],
            ),
          ),
          for (final row in isLong && !_showsAll ? rows.take(limit) : rows)
            _RowView(
              key: ValueKey('${name}_${row.name}'),
              name: '${name}_${row.name}',
              row: row,
            ),
          if (isLong)
            Padding(
              padding: const .fromLTRB(8, 4, 8, 0),
              child: Align(
                alignment: .centerLeft,
                child: Semantics(
                  identifier: '${name}_all',
                  child: RealmButton.quiet(
                    key: ValueKey('${name}_all'),
                    onPressed: () => setState(() => _showsAll = !_showsAll),
                    icon: Icon(
                      _showsAll ? RealmIcons.chevronUp : RealmIcons.chevronDown,
                    ),
                    child: Text(
                      _showsAll ? 'Show fewer' : 'Show all ${rows.length}',
                      semanticsLabel: _showsAll
                          ? 'Show fewer, ${widget.title}'
                          : 'Show all ${rows.length}, ${widget.title}',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RowView extends StatelessWidget {
  const _RowView({required this.name, required this.row, super.key});

  final String name;
  final StatisticsRow row;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const .symmetric(horizontal: 16, vertical: 6),
        child: Column(
          mainAxisAlignment: .center,
          crossAxisAlignment: .stretch,
          spacing: 5,
          children: [
            Row(
              spacing: 12,
              children: [
                if (row.color case final color?) CardColorMark(color: color),
                Expanded(child: Text(row.label, style: texts.body)),
                Text(row.value, style: texts.label),
              ],
            ),
            if (row.share case final share?)
              ExcludeSemantics(child: RealmProgressBar(value: share)),
          ],
        ),
      ),
    );
    return Semantics(
      identifier: name,
      child: row.onPressed == null
          ? MergeSemantics(child: content)
          : RealmPressable(onPressed: row.onPressed, child: content),
    );
  }
}

/// A dot in the color of a card. The name of the color stands beside it.
class CardColorMark extends StatelessWidget {
  /// Creates a dot.
  const CardColorMark({required this.color, super.key});

  final CardColor color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 14,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: .circle,
        color: cardColorAccent(color),
        // Or black is lost on a dark page.
        border: Border.all(color: context.colors.lineStrong),
      ),
    ),
  );
}

/// Lists [cards], which have [title] in common. A tap opens one of them.
Future<void> showStatisticsCards(
  BuildContext context, {
  required String title,
  required List<CardDefinition> cards,
  required GameWords words,
  required void Function(CardDefinition card) onOpenCard,
}) => showRealmDialog<void>(
  context: context,
  builder: (context) => RealmDialog(
    key: const ValueKey('corsair_statistics_dialog'),
    title: Text(title),
    maxWidth: 640,
    fillsWidth: true,
    scrolls: false,
    edge: 16,
    content: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Text(
          cards.length == 1 ? '1 card' : '${cards.length} cards',
          style: context.texts.small,
        ),
        Flexible(
          child: ListView.separated(
            // Only a short list may be lower than the dialog.
            shrinkWrap: cards.length <= 12,
            itemCount: cards.length,
            separatorBuilder: (_, _) => const RealmDivider(),
            itemBuilder: (_, index) {
              final card = cards[index];
              return Semantics(
                identifier: 'corsair_statistics_card_${card.id}',
                child: RealmTile(
                  key: ValueKey('corsair_statistics_card_${card.id}'),
                  padding: const .symmetric(horizontal: 8),
                  onPressed: () => onOpenCard(card),
                  title: Text(card.nameWithId),
                  subtitle: switch ([
                    card.effectText.trim(),
                    triggerLine(card, words),
                  ].where((text) => text.isNotEmpty).join(' ')) {
                    '' => null,
                    final text => EffectText(
                      text,
                      words: words,
                      style: context.texts.small,
                      maxLines: 3,
                    ),
                  },
                ),
              );
            },
          ),
        ),
      ],
    ),
    actions: [
      Semantics(
        identifier: 'corsair_statistics_cards_close',
        child: RealmButton.quiet(
          key: const ValueKey('corsair_statistics_cards_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ),
    ],
  ),
);

/// A choice that narrows down which cards count.
class StatisticsFilter<T extends Object> extends StatelessWidget {
  /// Creates a filter that is off while [value] is `null`.
  const StatisticsFilter({
    required this.name,
    required this.all,
    required this.value,
    required this.values,
    required this.labelOf,
    required this.onChanged,
    super.key,
  });

  /// Its key and identifier.
  final String name;

  /// What it says while it is off.
  final String all;
  final T? value;
  final List<T> values;
  // ignore: unsafe_variance, as in every control that has a choice
  final String Function(T value) labelOf;
  // ignore: unsafe_variance, as in every control that has a choice
  final ValueChanged<T?> onChanged;

  Future<void> _choose(BuildContext context) async {
    final choice = await showRealmMenu<T?>(
      context: context,
      selected: value,
      options: [
        RealmOption(
          key: ValueKey('${name}_any'),
          identifier: '${name}_any',
          value: null,
          child: Text(all),
        ),
        for (final value in values)
          RealmOption(
            key: ValueKey('${name}_${labelOf(value)}'),
            identifier: '${name}_${labelOf(value)}',
            value: value,
            child: Text(labelOf(value)),
          ),
      ],
    );
    if (choice != null && context.mounted) {
      onChanged(choice.value);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: RealmChip.action(
      key: ValueKey(name),
      onPressed: () => unawaited(_choose(context)),
      icon: const Icon(RealmIcons.chevronDown),
      child: Text(switch (value) {
        final value? => labelOf(value),
        null => all,
      }),
    ),
  );
}
