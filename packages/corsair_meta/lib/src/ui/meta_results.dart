import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'meta_labels.dart';

/// Ranking of the decks, and a table of all matchups.
class MetaResults extends StatefulWidget {
  const MetaResults({required this.report, required this.catalog, super.key});

  final MetaReport report;

  /// Knows the Leaders of the decks.
  final CardCatalog catalog;

  @override
  State<MetaResults> createState() => _MetaResultsState();
}

/// How the table names a deck: by the set and the name of its Leader.
typedef _LeaderLabel = ({String set, String name});

class _MetaResultsState extends State<MetaResults> {
  /// The deck and the opponent whose matchup is shown in full.
  (int, int)? _open;

  _LeaderLabel _leaderOf(int deck) {
    final id = widget.report.decks[deck].deck.leaderId;
    final leader = widget.catalog.require(id);
    return (set: leader.setCode, name: shortLeaderName(leader.name));
  }

  /// Like [_leaderOf], with the number of the card, where there is room for it.
  String _numberedLeader(int deck) {
    final id = widget.report.decks[deck].deck.leaderId;
    final leader = widget.catalog.require(id);
    return '${shortLeaderName(leader.name)} (${leader.printedId})';
  }

  /// How often people win with the Leader of [deck] against that of [opponent].
  RealRecord? _realOf(int deck, int opponent) =>
      widget.catalog.manifest.results?.matchup(
        widget.report.decks[deck].deck.leaderId,
        widget.report.decks[opponent].deck.leaderId,
      );

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final ranking = report.ranking;
    final source = widget.catalog.manifest.results?.source;
    final hasReal =
        source != null &&
        ranking.any((a) => ranking.any((b) => a != b && _realOf(a, b) != null));
    final leaders = [for (final deck in ranking) _leaderOf(deck)];
    // Decks with the same Leader also show their place in the ranking.
    final isShared = [
      for (final leader in leaders)
        leaders.where((other) => other == leader).length > 1,
    ];
    final labels = [
      for (final (place, leader) in leaders.indexed)
        if (isShared[place])
          (set: '${place + 1}. ${leader.set}'.trim(), name: leader.name)
        else
          leader,
    ];
    final open = _open;
    return MetaSection(
      icon: RealmIcons.chartBar,
      title: 'Results',
      hint:
          'Win rates when the computer plays every deck, after '
          '${report.gamesPlayed} matches. People can do better with some '
          'decks than it does.',
      children: [
        if (report.firstTurnWinRate case final rate?)
          Semantics(
            identifier: 'corsair_meta_first_turn',
            container: true,
            child: Text(
              'The player who goes first wins ${percent(rate)} of all matches.',
              style: context.texts.label,
            ),
          ),
        for (final (place, deck) in ranking.indexed)
          _RankingRow(
            place: place + 1,
            name: report.decks[deck].deck.name,
            leader: _numberedLeader(deck),
            winRate: report.winRate(deck),
            goingFirst: report.winRateGoingFirst(deck),
            goingSecond: report.winRateGoingSecond(deck),
          ),
        Text(
          'The number on the right is for a random opponent, who may play the '
          'same deck. Those matches count as 50%. Going first and going second '
          'count only matches against other decks.',
          style: context.texts.small,
        ),
        const RealmDivider(),
        Text(
          'Each row shows how often a deck beats the deck of that column: in '
          'all matches, when it goes 1st, and when it goes 2nd. Tap a field '
          'for more.'
          '${isShared.contains(true) ? ' Decks with the same Leader have '
                    'their number from the list above.' : ''}',
          style: context.texts.small,
        ),
        if (hasReal)
          Text(
            '“Real” is how often people win with that Leader against the '
            'other, with all kinds of decks. Trust it more than the computer. '
            '$source',
            style: context.texts.small,
          ),
        // Without its headings, copied numbers say nothing.
        SelectionContainer.disabled(
          child: _MatchupTable(
            report: report,
            realOf: hasReal ? _realOf : null,
            ranking: ranking,
            labels: labels,
            open: open,
            onOpen: (matchup) => setState(() => _open = matchup),
          ),
        ),
        if (open != null)
          Semantics(
            liveRegion: true,
            child: _MatchupDetails(
              report: report,
              matchup: open,
              real: _realOf(open.$1, open.$2),
            ),
          ),
      ],
    );
  }
}

class _RankingRow extends StatelessWidget {
  const _RankingRow({
    required this.place,
    required this.name,
    required this.leader,
    required this.winRate,
    required this.goingFirst,
    required this.goingSecond,
  });

  final int place;
  final String name;
  final String leader;
  final double winRate;
  final double? goingFirst;
  final double? goingSecond;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label:
        '$place. $name, $leader, ${percent(winRate)}, '
        'going first ${percentOrDash(goingFirst)}, '
        'going second ${percentOrDash(goingSecond)}',
    excludeSemantics: true,
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 4,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(child: Text('$place. $name', style: context.texts.label)),
            Text(percent(winRate), style: context.texts.name),
          ],
        ),
        RealmProgressBar(value: winRate),
        Wrap(
          spacing: 16,
          children: [
            Text(leader, style: context.texts.small),
            // Together on one line, if they fit.
            Wrap(
              spacing: 16,
              children: [
                Text(
                  'Going first ${percentOrDash(goingFirst)}',
                  style: context.texts.small,
                ),
                Text(
                  'Going second ${percentOrDash(goingSecond)}',
                  style: context.texts.small,
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );
}

class _MatchupTable extends StatelessWidget {
  const _MatchupTable({
    required this.report,
    required this.realOf,
    required this.ranking,
    required this.labels,
    required this.open,
    required this.onOpen,
  });

  final MetaReport report;

  /// Results of people, or `null` if there are none for these decks.
  final RealRecord? Function(int deck, int opponent)? realOf;
  final List<int> ranking;

  /// Names of the decks, in the order of [ranking].
  final List<_LeaderLabel> labels;
  final (int, int)? open;
  final ValueChanged<(int, int)> onOpen;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final width = 8 + scaler.scale(14) * 6;
    // Three lines of text, or four.
    final height = 12 + scaler.scale(14) * (realOf == null ? 4 : 5);
    return LayoutBuilder(
      builder: (context, constraints) => _table(
        width: width,
        height: height,
        // Leaves room for the columns, also with large text.
        nameWidth: math.min(width, constraints.maxWidth * 0.4),
      ),
    );
  }

  Widget _table({
    required double width,
    required double height,
    required double nameWidth,
  }) {
    return Row(
      crossAxisAlignment: .start,
      children: [
        // Stays in view while the columns scroll.
        Column(
          children: [
            SizedBox(height: height),
            for (final label in labels)
              SizedBox(
                width: nameWidth,
                height: height,
                child: _LeaderName(label: label, align: .start),
              ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('corsair_meta_table'),
            scrollDirection: .horizontal,
            child: Column(
              children: [
                Row(
                  children: [
                    for (final label in labels)
                      SizedBox(
                        width: width,
                        height: height,
                        child: _LeaderName(label: label, align: .center),
                      ),
                  ],
                ),
                for (final (row, deck) in ranking.indexed)
                  Row(
                    children: [
                      for (final (column, opponent) in ranking.indexed)
                        SizedBox(
                          width: width,
                          height: height,
                          child: Padding(
                            padding: const .all(1),
                            child: row == column
                                ? const _Mirror()
                                : _Cell(
                                    key: ValueKey(
                                      'corsair_meta_cell_${row}_$column',
                                    ),
                                    label:
                                        '${report.decks[deck].deck.name} '
                                        'against '
                                        '${report.decks[opponent].deck.name}',
                                    record: report.matchup(deck, opponent),
                                    real: realOf?.call(deck, opponent),
                                    isOpen: open == (deck, opponent),
                                    onPressed: () => onOpen((deck, opponent)),
                                  ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The heading of a row or a column. The fields say it to screen readers.
class _LeaderName extends StatelessWidget {
  const _LeaderName({required this.label, required this.align});

  final _LeaderLabel label;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return ExcludeSemantics(
      child: Padding(
        padding: const .symmetric(horizontal: 4),
        child: Column(
          mainAxisAlignment: .center,
          crossAxisAlignment: .stretch,
          children: [
            if (label.set.isNotEmpty)
              Text(
                label.set,
                style: texts.tiny,
                textAlign: align,
                maxLines: 1,
                overflow: .ellipsis,
              ),
            Text(
              label.name,
              style: texts.tiny.copyWith(color: texts.color, fontWeight: .w700),
              textAlign: align,
              maxLines: 2,
              overflow: .ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

/// A deck against itself.
class _Mirror extends StatelessWidget {
  const _Mirror();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: Text('–', style: TextStyle(color: context.colors.inkSoft)),
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.label,
    required this.record,
    required this.real,
    required this.isOpen,
    required this.onPressed,
    super.key,
  });

  final String label;
  final MatchupRecord record;
  final RealRecord? real;
  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    final winRate = record.winRate;
    final real = this.real;
    final first = percentOrDash(record.winRateGoingFirst);
    final second = percentOrDash(record.winRateGoingSecond);
    final (ground, ink) = switch (winRate) {
      >= 0.55 => (colors.leafSoft, colors.onLeafSoft),
      <= 0.45 => (colors.dangerSoft, colors.onDangerSoft),
      _ => (colors.sunken, colors.ink),
    };
    return RealmPressable(
      onPressed: onPressed,
      selected: isOpen,
      corners: .circular(6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ground,
          borderRadius: .circular(6),
          border: isOpen ? .all(color: colors.brand, width: 2) : null,
        ),
        child: Semantics(
          label:
              '$label: ${percent(winRate)}, going first $first, '
              'going second $second'
              '${real == null ? '' : ', real ${percent(real.winRate)}'}',
          excludeSemantics: true,
          child: Column(
            mainAxisAlignment: .center,
            children: [
              Text(
                percent(winRate),
                style: texts.label.copyWith(color: ink, fontWeight: .w700),
              ),
              Text('1st $first', style: texts.tiny.copyWith(color: ink)),
              Text('2nd $second', style: texts.tiny.copyWith(color: ink)),
              if (real != null)
                Text(
                  'Real ${percent(real.winRate)}',
                  style: texts.tiny.copyWith(color: ink, fontWeight: .w700),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MatchupDetails extends StatelessWidget {
  const _MatchupDetails({
    required this.report,
    required this.matchup,
    required this.real,
  });

  final MetaReport report;
  final (int, int) matchup;
  final RealRecord? real;

  @override
  Widget build(BuildContext context) {
    final (deck, opponent) = matchup;
    final record = report.matchup(deck, opponent);
    final (:low, :high) = record.winRateRange;
    final first = percentOrDash(record.winRateGoingFirst);
    final second = percentOrDash(record.winRateGoingSecond);
    return Column(
      key: const ValueKey('corsair_meta_matchup'),
      crossAxisAlignment: .stretch,
      spacing: 4,
      children: [
        Text(
          '${report.decks[deck].deck.name} against '
          '${report.decks[opponent].deck.name}',
          style: context.texts.name,
        ),
        Text(
          'Wins ${percent(record.winRate)} of ${record.games} matches. With '
          'many more, the computer would most likely win between '
          '${percent(low)} and ${percent(high)}.',
        ),
        Text(
          '$first when it goes first, $second when it '
          'goes second. A match takes ${record.averageTurns.round()} turns.',
        ),
        if (real case (:final winRate, :final matches))
          Text(
            'People win ${percent(winRate)} of $matches real matches between '
            'these Leaders.',
          ),
      ],
    );
  }
}
