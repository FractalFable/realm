import 'dart:async';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_frame.dart';
import 'card_statistics.dart';
import 'statistics_labels.dart';
import 'statistics_parts.dart';

/// Shows what the cards of a catalog do, and how often: effects, when they
/// happen, what they cost, and what is printed on the cards. Each number of
/// cards leads to them.
class StatisticsScreen extends StatefulWidget {
  /// Creates the statistics of [catalog].
  const StatisticsScreen({
    required this.catalog,
    required this.onOpenCatalog,
    super.key,
    this.cardActions,
  });

  /// The cards to count.
  final CardCatalog catalog;

  /// Leads back to the cards.
  final VoidCallback onOpenCatalog;

  /// What the player can do with a card, shown with its details.
  final Widget Function(CardDefinition card)? cardActions;

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  late CardStatistics _all;

  /// Those that fit the filters.
  late CardStatistics _shown;
  CardColor? _color;
  CardType? _type;
  String? _set;

  bool get _isFiltered => _color != null || _type != null || _set != null;

  @override
  void initState() {
    super.initState();
    _countAll();
  }

  @override
  void didUpdateWidget(StatisticsScreen old) {
    super.didUpdateWidget(old);
    if (!identical(old.catalog, widget.catalog)) {
      _color = null;
      _type = null;
      _set = null;
      _countAll();
    }
  }

  void _countAll() {
    _all = CardStatistics(widget.catalog.byId.values);
    _shown = _all;
  }

  void _filter(VoidCallback change) => setState(() {
    change();
    _shown = _isFiltered
        ? CardStatistics(
            _all.cards.where(
              (card) =>
                  (_color == null || card.colors.contains(_color)) &&
                  (_type == null || card.type == _type) &&
                  (_set == null || card.setCode == _set),
            ),
          )
        : _all;
  });

  void _openCard(CardDefinition card) => unawaited(
    CardDetailSheet.show(
      context,
      card: card,
      catalog: widget.catalog,
      actions: widget.cardActions?.call(card),
    ),
  );

  VoidCallback _opens(String title, List<CardDefinition> cards) =>
      () => unawaited(
        showStatisticsCards(
          context,
          title: title,
          cards: cards,
          words: widget.catalog.words,
          onOpenCard: _openCard,
        ),
      );

  /// A line for each of [tallies], with bars that compare them to the longest.
  /// Percentages are of [of] cards, or of all that count.
  List<StatisticsRow> _rows<K>(
    List<Tally<K>> tallies,
    String Function(K what) labelOf, {
    String Function(K what)? nameOf,
    CardColor? Function(K what)? colorOf,
    int? of,
  }) {
    final total = of ?? _shown.cards.length;
    final most = tallies.fold(0, (most, t) => max(most, t.cards.length));
    return [
      for (final (:what, :cards) in tallies)
        StatisticsRow(
          name: nameOf?.call(what) ?? '$what',
          label: labelOf(what),
          value: '${cards.length} · ${_percent(cards.length, total)}',
          share: cards.length / most,
          color: colorOf?.call(what),
          onPressed: _opens(labelOf(what), cards),
        ),
    ];
  }

  static String _percent(int count, int total) {
    final percent = 100 * count / total;
    return percent < 1 ? '<1%' : '${percent.round()}%';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      Padding(
        padding: const .fromLTRB(4, 4, 16, 0),
        child: Row(
          children: [
            Semantics(
              identifier: 'corsair_statistics_back',
              child: RealmIconButton(
                key: const ValueKey('corsair_statistics_back'),
                tooltip: 'Back to the catalog',
                onPressed: widget.onOpenCatalog,
                icon: const Icon(RealmIcons.arrowLeft),
              ),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text('Card Statistics', style: context.texts.heading),
              ),
            ),
          ],
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final columns = (constraints.maxWidth / (400 * scale))
                .floor()
                .clamp(1, 3);
            return SingleChildScrollView(
              key: const ValueKey('corsair_statistics_scroll'),
              padding: const .fromLTRB(16, 8, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1800),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: 16,
                    children: [
                      _filters(),
                      if (_shown.cards.isEmpty)
                        Text(
                          'No cards fit these filters.',
                          key: const ValueKey('corsair_statistics_empty'),
                          style: context.texts.body,
                        )
                      else ...[
                        _overview(isWide: columns > 1),
                        _columns(columns),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );

  Widget _filters() => Wrap(
    spacing: 8,
    runSpacing: 4,
    crossAxisAlignment: .center,
    children: [
      StatisticsFilter(
        name: 'corsair_statistics_color',
        all: 'All colors',
        value: _color,
        values: [for (final (:what, cards: _) in _all.colors) what],
        labelOf: formatCardColorLabel,
        onChanged: (color) => _filter(() => _color = color),
      ),
      StatisticsFilter(
        name: 'corsair_statistics_type',
        all: 'All types',
        value: _type,
        values: [for (final (:what, cards: _) in _all.types) what],
        labelOf: widget.catalog.words.cardType,
        onChanged: (type) => _filter(() => _type = type),
      ),
      if (_all.sets.length > 1)
        StatisticsFilter(
          name: 'corsair_statistics_set',
          all: 'All sets',
          value: _set,
          values: [for (final (:what, cards: _) in _all.sets) what],
          labelOf: (set) => set,
          onChanged: (set) => _filter(() => _set = set),
        ),
      if (_isFiltered)
        Semantics(
          identifier: 'corsair_statistics_clear',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_statistics_clear'),
            onPressed: () => _filter(() {
              _color = null;
              _type = null;
              _set = null;
            }),
            icon: const Icon(RealmIcons.funnelX),
            child: const Text('Clear filters'),
          ),
        ),
    ],
  );

  Widget _overview({required bool isWide}) {
    final words = widget.catalog.words;
    final stats = _shown;
    Widget figure(String name, String label, List<CardDefinition> cards) =>
        _Figure(
          name: 'corsair_statistics_$name',
          value: '${cards.length}',
          label: label,
          onPressed: cards.isEmpty ? null : _opens(label, cards),
        );
    final figures = [
      figure('cards', stats.cards.length == 1 ? 'Card' : 'Cards', stats.cards),
      _Figure(
        name: 'corsair_statistics_kinds',
        value: '${stats.effects.length}',
        label: 'Kinds of effects',
      ),
      figure('triggers', 'With a [${words.trigger}]', stats.withLifeTrigger),
      figure('once', 'Usable once a turn', stats.oncePerTurn),
      figure('plain', 'Without any effect', stats.withoutEffect),
    ];
    return RealmCard(
      padding: const .all(8),
      child: isWide
          ? Row(
              children: [for (final figure in figures) Expanded(child: figure)],
            )
          : Wrap(children: figures),
    );
  }

  /// The sections, which stay in their column whatever the filters are.
  Widget _columns(int count) {
    final sections = _sections();
    return Row(
      crossAxisAlignment: .start,
      spacing: 16,
      children: [
        for (var column = 0; column < count; column++)
          Expanded(
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                for (var i = column; i < sections.length; i += count)
                  if (sections[i].rows.isNotEmpty) sections[i],
              ],
            ),
          ),
      ],
    );
  }

  List<StatisticsSection> _sections() {
    final words = widget.catalog.words;
    final labels = StatisticsLabels(words);
    final stats = _shown;
    final characters = stats.cards.where((c) => c.type == .character).length;
    StatisticsSection section(
      String name,
      IconData icon,
      String title,
      List<StatisticsRow> rows, {
      String? hint,
      int limit = 12,
    }) => StatisticsSection(
      key: ValueKey('corsair_statistics_$name'),
      name: 'corsair_statistics_$name',
      icon: icon,
      title: title,
      hint: hint,
      rows: rows,
      limit: limit,
    );

    return [
      section(
        'effect',
        RealmIcons.sparkle,
        'What effects do',
        _rows(stats.effects, labels.effect, nameOf: (kind) => kind.name),
        hint:
            'How many cards do it. One card can do several things. Tap a line '
            'to see its cards.',
      ),
      section(
        'when',
        RealmIcons.clock,
        'When effects work',
        _rows(stats.triggers, labels.trigger, nameOf: (kind) => kind.name),
      ),
      section(
        'strength',
        RealmIcons.palette,
        'What each color is known for',
        _strengthRows(labels),
        hint:
            'How many cards of the color do it, and how many times as often as '
            'the average card here.',
        limit: 18,
      ),
      section(
        'cost',
        RealmIcons.coins,
        'What effects cost',
        _rows(stats.costs, labels.cost, nameOf: (kind) => kind.name),
      ),
      section(
        'condition',
        RealmIcons.question,
        'What effects depend on',
        _rows(stats.conditions, labels.condition, nameOf: (kind) => kind.name),
      ),
      section(
        'keyword',
        RealmIcons.shieldStar,
        'Keywords',
        _rows(stats.keywords, words.keyword, nameOf: (kind) => kind.name),
        hint: 'Cards that have it or give it.',
      ),
      section(
        'only',
        RealmIcons.star,
        'Only one card does this',
        _isFiltered ? const [] : _onlyRows(labels),
      ),
      section('longest', RealmIcons.scroll, 'Cards that do the most', [
        for (final card in stats.longest(10))
          StatisticsRow(
            name: card.id,
            label: card.nameWithId,
            value: '${CardStatistics.partsOf(card)} parts',
            onPressed: () => _openCard(card),
          ),
      ], hint: _partsHint),
      section(
        'types',
        RealmIcons.cards,
        'Types',
        _rows(stats.types, words.cardType, nameOf: (type) => type.name),
      ),
      section(
        'play_cost',
        RealmIcons.chartBar,
        'Cost to play',
        _rows(stats.playCosts, (cost) => 'Cost $cost', nameOf: (c) => '$c'),
        limit: 14,
      ),
      section(
        'power',
        RealmIcons.sword,
        'Power of ${words.characters}',
        _rows(
          stats.powers,
          (power) => '$power power',
          nameOf: (p) => '$p',
          of: characters,
        ),
        limit: 14,
      ),
      section(
        'colors',
        RealmIcons.palette,
        'Colors',
        _rows(
          stats.colors,
          formatCardColorLabel,
          nameOf: (color) => color.name,
          colorOf: (color) => color,
        ),
        hint: 'A card with two colors counts for both.',
      ),
      section(
        'trait',
        RealmIcons.usersThree,
        'Traits',
        _rows(stats.traits, (trait) => trait),
      ),
      section(
        'sets',
        RealmIcons.package,
        'How much each set does',
        _set == null ? _setRows() : const [],
        hint: 'Parts for each card on average. $_partsHint',
        limit: 24,
      ),
      section(
        'counter',
        RealmIcons.shield,
        '${words.counter} of ${words.characters}',
        _rows(
          stats.counters,
          (counter) => counter == 0 ? 'No ${words.counter}' : '+$counter',
          nameOf: (counter) => '$counter',
          of: characters,
        ),
      ),
      section(
        'attribute',
        RealmIcons.crosshair,
        'Attributes',
        _rows(
          stats.attributes,
          formatCardAttributeLabel,
          nameOf: (attribute) => attribute.name,
        ),
      ),
    ];
  }

  static const _partsHint =
      'Each keyword, effect, cost, and condition is one part.';

  List<StatisticsRow> _strengthRows(StatisticsLabels labels) => [
    // One color cannot be compared with others.
    if (_color == null)
      for (final MapEntry(key: color, value: strengths)
          in _shown.strengths().entries)
        for (final (:effect, :times, :cards) in strengths)
          StatisticsRow(
            name: '${color.name}_${effect.name}',
            label: '${formatCardColorLabel(color)}: ${labels.effect(effect)}',
            value: '${cards.length} · ${times.toStringAsFixed(1)}×',
            color: color,
            onPressed: _opens(
              '${formatCardColorLabel(color)}: ${labels.effect(effect)}',
              cards,
            ),
          ),
  ];

  List<StatisticsRow> _onlyRows(StatisticsLabels labels) => [
    for (final (name, label, cards) in [
      for (final (:what, :cards) in _shown.effects)
        (what.name, labels.effect(what), cards),
      for (final (:what, :cards) in _shown.triggers)
        (what.name, labels.trigger(what), cards),
    ])
      if (cards case [final card])
        StatisticsRow(
          name: name,
          label: '$label: ${card.nameWithId}',
          value: '',
          onPressed: () => _openCard(card),
        ),
  ];

  List<StatisticsRow> _setRows() {
    final sets = [
      for (final (:what, :cards) in _shown.sets)
        (
          set: what,
          cards: cards,
          parts:
              cards.fold(0, (sum, c) => sum + CardStatistics.partsOf(c)) /
              cards.length,
        ),
    ];
    final most = sets.fold<double>(0, (most, set) => max(most, set.parts));
    return [
      for (final (:set, :cards, :parts) in sets)
        StatisticsRow(
          name: set,
          label:
              '$set (${cards.length == 1 ? '1 card' : '${cards.length} cards'})',
          value: parts.toStringAsFixed(1),
          share: most == 0 ? 0 : parts / most,
          onPressed: _opens(set, cards),
        ),
    ];
  }
}

/// A single number, with what it counts below it.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.name,
    required this.value,
    required this.label,
    this.onPressed,
  });

  final String name;
  final String value;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final content = Padding(
      padding: const .symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Text(value, style: texts.figure),
          Text(label, style: texts.small),
        ],
      ),
    );
    return Semantics(
      identifier: name,
      child: onPressed == null
          ? MergeSemantics(key: ValueKey(name), child: content)
          : RealmPressable(
              key: ValueKey(name),
              onPressed: onPressed,
              child: content,
            ),
    );
  }
}
