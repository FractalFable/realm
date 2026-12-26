import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'meta_labels.dart';

/// Ranking of the decks, and a table of all matchups.
class MetaResults extends StatefulWidget {
  const MetaResults({required this.report, super.key});

  final MetaReport report;

  @override
  State<MetaResults> createState() => _MetaResultsState();
}

class _MetaResultsState extends State<MetaResults> {
  /// The deck and the opponent whose matchup is shown in full.
  (int, int)? _open;

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final ranking = report.ranking;
    final open = _open;
    return MetaSection(
      icon: RealmIcons.chartBar,
      title: 'Results',
      hint:
          'Win rates when the computer plays every deck, after '
          '${report.gamesPlayed} matches. People can do better with some '
          'decks than it does.',
      children: [
        for (final (place, deck) in ranking.indexed)
          _RankingRow(
            place: place + 1,
            name: report.decks[deck].deck.name,
            winRate: report.winRate(deck),
          ),
        const RealmDivider(),
        Text(
          'Each row shows how often a deck beats the deck of that column. Tap '
          'a number for more.',
          style: context.texts.small,
        ),
        _MatchupTable(
          report: report,
          ranking: ranking,
          open: open,
          onOpen: (matchup) => setState(() => _open = matchup),
        ),
        if (open != null)
          Semantics(
            liveRegion: true,
            child: _MatchupDetails(report: report, matchup: open),
          ),
      ],
    );
  }
}

class _RankingRow extends StatelessWidget {
  const _RankingRow({
    required this.place,
    required this.name,
    required this.winRate,
  });

  final int place;
  final String name;
  final double winRate;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$place. $name, ${percent(winRate)}',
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
      ],
    ),
  );
}

class _MatchupTable extends StatelessWidget {
  const _MatchupTable({
    required this.report,
    required this.ranking,
    required this.open,
    required this.onOpen,
  });

  final MetaReport report;
  final List<int> ranking;
  final (int, int)? open;
  final ValueChanged<(int, int)> onOpen;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final scaler = MediaQuery.textScalerOf(context);
    final width = 16 + scaler.scale(44);
    final height = 24 + scaler.scale(24);
    Widget place(int index) => SizedBox(
      width: 8 + scaler.scale(24),
      height: height,
      child: Center(
        child: ExcludeSemantics(child: Text('${index + 1}', style: texts.name)),
      ),
    );
    return Row(
      crossAxisAlignment: .start,
      children: [
        // Stays in view while the columns scroll.
        Column(
          children: [
            SizedBox(height: height),
            for (var row = 0; row < ranking.length; row++) place(row),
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
                    for (var column = 0; column < ranking.length; column++)
                      SizedBox(
                        width: width,
                        child: Center(child: place(column)),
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
                                    winRate: report
                                        .matchup(deck, opponent)
                                        .winRate,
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
    required this.winRate,
    required this.isOpen,
    required this.onPressed,
    super.key,
  });

  final String label;
  final double winRate;
  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
        child: Center(
          child: Text(
            percent(winRate),
            semanticsLabel: '$label: ${percent(winRate)}',
            style: context.texts.label.copyWith(color: ink),
          ),
        ),
      ),
    );
  }
}

class _MatchupDetails extends StatelessWidget {
  const _MatchupDetails({required this.report, required this.matchup});

  final MetaReport report;
  final (int, int) matchup;

  static double _share(int wins, int losses) =>
      wins + losses == 0 ? 0.5 : wins / (wins + losses);

  @override
  Widget build(BuildContext context) {
    final (deck, opponent) = matchup;
    final record = report.matchup(deck, opponent);
    final (:low, :high) = record.winRateRange;
    final first = _share(record.winsGoingFirst, record.lossesGoingFirst);
    final second = _share(record.winsGoingSecond, record.lossesGoingSecond);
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
          'Wins ${percent(record.winRate)} of ${record.games} matches. The '
          'real rate is most likely between ${percent(low)} and '
          '${percent(high)}.',
        ),
        Text(
          '${percent(first)} when it goes first, ${percent(second)} when it '
          'goes second. A match takes ${record.averageTurns.round()} turns.',
        ),
      ],
    );
  }
}
