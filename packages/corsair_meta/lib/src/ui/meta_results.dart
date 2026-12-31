import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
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

/// How the table names a deck: by the number and the name of its Leader.
typedef _LeaderLabel = ({String number, String name});

class _MetaResultsState extends State<MetaResults> {
  /// The deck and the opponent whose matchup is shown in full.
  (int, int)? _open;

  _LeaderLabel _leaderOf(int deck) {
    final id = widget.report.decks[deck].deck.leaderId;
    final leader = widget.catalog.require(id);
    return (number: leader.printedId, name: shortLeaderName(leader.name));
  }

  String _numberedLeader(int deck) {
    final (:number, :name) = _leaderOf(deck);
    return '$name ($number)';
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
    final leaders = [for (final deck in ranking) _leaderOf(deck)];
    // Decks with the same Leader also show their place in the ranking.
    final isShared = [
      for (final leader in leaders)
        leaders.where((other) => other == leader).length > 1,
    ];
    final labels = [
      for (final (place, leader) in leaders.indexed)
        if (isShared[place])
          (number: '${place + 1}. ${leader.number}', name: leader.name)
        else
          leader,
    ];
    final open = _open;
    return TitledCard(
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
              'The player who goes first wins ${percentText(rate)} of all matches.',
              style: context.texts.label,
            ),
          ),
        MetaGrid(
          minWidth: 340,
          children: [
            for (final (place, deck) in ranking.indexed)
              _RankingRow(
                place: place + 1,
                name: report.decks[deck].deck.name,
                leader: _numberedLeader(deck),
                winRate: report.winRate(deck),
                goingFirst: report.winRateGoingFirst(deck),
                goingSecond: report.winRateGoingSecond(deck),
              ),
          ],
        ),
        Text(
          'The number on the right is for a random opponent, who may play the '
          'same deck. Those matches count as 50%. Going first and going second '
          'count only matches against other decks.',
          style: context.texts.small,
        ),
        const RealmDivider(),
        Text(
          'Each row shows how often a deck beats the deck of that column: '
          'above the line when it goes 1st, below when it goes 2nd. Green '
          'means that it wins more than half of those matches, yellow that it '
          'does not, and gray that there are no matches yet. Tap a field for '
          'all of its matches together.'
          '${isShared.contains(true) ? ' Decks with the same Leader have '
                    'their number from the list above.' : ''}',
          style: context.texts.small,
        ),
        // Without its headings, copied numbers say nothing.
        SelectionContainer.disabled(
          child: _MatchupTable(
            report: report,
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
              source: widget.catalog.manifest.results?.source,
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
        '$place. $name, $leader, ${percentText(winRate)}, '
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
            Text(percentText(winRate), style: context.texts.name),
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
    required this.ranking,
    required this.labels,
    required this.open,
    required this.onOpen,
  });

  final MetaReport report;

  final List<int> ranking;

  /// Names of the decks, in the order of [ranking].
  final List<_LeaderLabel> labels;
  final (int, int)? open;
  final ValueChanged<(int, int)> onOpen;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final width = 8 + scaler.scale(14) * 6;
    // Three lines of text, and two.
    final headHeight = 8 + scaler.scale(14) * 4;
    final height = math.max<double>(50, 4 + scaler.scale(14) * 3.8);
    return LayoutBuilder(
      builder: (context, constraints) => _table(
        width: width,
        headHeight: headHeight,
        height: height,
        // Leaves room for the columns, also with large text.
        nameWidth: math.min(width, constraints.maxWidth * 0.4),
      ),
    );
  }

  Widget _table({
    required double width,
    required double headHeight,
    required double height,
    required double nameWidth,
  }) {
    return Row(
      crossAxisAlignment: .start,
      children: [
        // Stays in view while the columns scroll.
        Column(
          children: [
            SizedBox(
              width: nameWidth,
              height: headHeight,
              child: Align(
                alignment: .bottomLeft,
                child: SizedBox(
                  width: math.min(width, nameWidth),
                  height: height,
                  child: const Padding(padding: .all(1), child: _Legend()),
                ),
              ),
            ),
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
                        height: headHeight,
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
            if (label.number.isNotEmpty)
              Text(
                label.number,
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

/// Win rates of one matchup, going first above a diagonal line and going
/// second below it.
class _Cell extends StatelessWidget {
  const _Cell({
    required this.label,
    required this.record,
    required this.isOpen,
    required this.onPressed,
    super.key,
  });

  final String label;
  final MatchupRecord record;
  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final MatchupRecord(:winRateGoingFirst, :winRateGoingSecond) = record;
    final first = percentOrDash(winRateGoingFirst);
    final second = percentOrDash(winRateGoingSecond);
    return RealmPressable(
      onPressed: onPressed,
      selected: isOpen,
      corners: .circular(6),
      child: Semantics(
        label:
            '$label: ${percentText(record.winRate)}, going first $first, '
            'going second $second',
        excludeSemantics: true,
        child: _Split(
          first: first,
          second: second,
          firstColors: _colorsOf(context.colors, winRateGoingFirst),
          secondColors: _colorsOf(context.colors, winRateGoingSecond),
          isOpen: isOpen,
        ),
      ),
    );
  }

  /// Green if the deck wins more than it loses, as the number shown says.
  static _HalfColors _colorsOf(RealmColors colors, double? winRate) =>
      switch (winRate) {
        null => (ground: colors.sunken, ink: colors.inkSoft),
        final rate when (rate * 100).round() > 50 => (
          ground: Color.lerp(colors.leafSoft, colors.leaf, 0.2)!,
          ink: colors.onLeafSoft,
        ),
        _ => (
          ground: Color.lerp(colors.emberSoft, colors.ember, 0.25)!,
          ink: colors.onEmberSoft,
        ),
      };
}

/// In the empty corner of the table: which half of a field is which.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final half = (ground: colors.sunken, ink: colors.ink);
    return ExcludeSemantics(
      child: _Split(
        first: '1st',
        second: '2nd',
        firstColors: half,
        secondColors: half,
      ),
    );
  }
}

typedef _HalfColors = ({Color ground, Color ink});

/// A field in two halves, with a line from the bottom left to the top right.
class _Split extends StatelessWidget {
  const _Split({
    required this.first,
    required this.second,
    required this.firstColors,
    required this.secondColors,
    this.isOpen = false,
  });

  final String first;
  final String second;
  final _HalfColors firstColors;
  final _HalfColors secondColors;
  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    final style = context.texts.label.copyWith(fontWeight: .w700, height: 1.2);
    Widget half(String text, Color ink, Alignment alignment) => Align(
      alignment: alignment,
      child: Text(text, style: style.copyWith(color: ink), maxLines: 1),
    );
    return CustomPaint(
      painter: _SplitPainter(
        first: firstColors.ground,
        second: secondColors.ground,
        line: context.colors.surface,
        frame: isOpen ? context.colors.ink : null,
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 8, vertical: 4),
        child: Stack(
          fit: .expand,
          children: [
            half(first, firstColors.ink, .topLeft),
            half(second, secondColors.ink, .bottomRight),
          ],
        ),
      ),
    );
  }
}

class _SplitPainter extends CustomPainter {
  const _SplitPainter({
    required this.first,
    required this.second,
    required this.line,
    required this.frame,
  });

  final Color first;
  final Color second;
  final Color line;

  /// Around the field that is open.
  final Color? frame;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, const .circular(6));
    final Size(:width, :height) = size;
    canvas
      ..save()
      ..clipRRect(box)
      ..drawRect(Offset.zero & size, Paint()..color = second)
      ..drawPath(
        Path()
          ..lineTo(width, 0)
          ..lineTo(0, height)
          ..close(),
        Paint()..color = first,
      )
      ..drawLine(
        Offset(width, 0),
        Offset(0, height),
        Paint()
          ..color = line
          ..strokeWidth = 1.5,
      )
      ..restore();
    if (frame case final frame?) {
      canvas.drawRRect(
        box.deflate(1),
        Paint()
          ..color = frame
          ..style = .stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_SplitPainter old) =>
      old.first != first ||
      old.second != second ||
      old.line != line ||
      old.frame != frame;
}

class _MatchupDetails extends StatelessWidget {
  const _MatchupDetails({
    required this.report,
    required this.matchup,
    required this.real,
    required this.source,
  });

  final MetaReport report;
  final (int, int) matchup;

  /// How people did, if that is known.
  final RealRecord? real;

  /// Where [real] is from.
  final String? source;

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
          'Wins ${percentText(record.winRate)} of ${record.games} matches. With '
          'many more, the computer would most likely win between '
          '${percentText(low)} and ${percentText(high)}.',
        ),
        Text(
          '$first when it goes first, $second when it '
          'goes second. A match takes ${record.averageTurns.round()} turns.',
        ),
        if (real case (:final winRate, :final matches))
          Text(
            'People win ${percentText(winRate)} of $matches real matches between '
            'these Leaders, with all kinds of decks. Trust that more than the '
            'computer.${source == null ? '' : ' $source'}',
          ),
      ],
    );
  }
}
