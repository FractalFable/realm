import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'statistics_controls.dart';
import 'statistics_strings.dart';

/// One column of a [SalesChart]: its full name, what the axis says below it, if
/// anything, and what was sold.
typedef SalesColumn = ({String name, String? tick, SalesDto sales});

/// Half the height of the axis for sales of up to [highest] minor units: a
/// round number, so that the lines of the chart are easy to read.
@visibleForTesting
int halfAxis(int highest) {
  for (var power = 1; ; power *= 10) {
    for (final step in const [1, 2, 5]) {
      if (step * power * 2 >= highest) {
        return step * power;
      }
    }
  }
}

/// Columns for the sales over time, or the same as a table.
///
/// Above them is one column in words: the one that is pointed at, or the best.
class SalesChart extends StatefulWidget {
  /// Creates a chart. Its controls are named after [id].
  const SalesChart({
    required this.id,
    required this.title,
    required this.currencyCode,
    required this.columns,
    this.countsReceipts = false,
    super.key,
  });

  /// Tells the charts on one screen apart.
  final String id;

  /// What the chart shows.
  final String title;

  /// The currency of all amounts.
  final String currencyCode;

  /// From left to right.
  final List<SalesColumn> columns;

  /// Whether the columns count the till's receipts, and not orders.
  final bool countsReceipts;

  @override
  State<SalesChart> createState() => _SalesChartState();
}

class _SalesChartState extends State<SalesChart> {
  bool _isTable = false;
  int? _chosen;

  @override
  void didUpdateWidget(SalesChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.columns.length != widget.columns.length) {
      _chosen = null;
    }
  }

  Money _money(int amount) =>
      Money(minorUnits: amount, currencyCode: widget.currencyCode);

  String _count(StatisticsStrings strings, int count) => widget.countsReceipts
      ? strings.receiptCount(count)
      : strings.orderCount(count);

  @override
  Widget build(BuildContext context) {
    final strings = StatisticsStrings.of(context);
    final theme = Theme.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                statisticsControl(
                  '${widget.id}_table_button',
                  (key) => IconButton(
                    key: key,
                    tooltip:
                        '${widget.title}: '
                        '${_isTable ? strings.asChart : strings.asTable}',
                    icon: Icon(
                      _isTable ? Icons.bar_chart : Icons.table_rows_outlined,
                    ),
                    onPressed: () => setState(() => _isTable = !_isTable),
                  ),
                ),
              ],
            ),
            if (_isTable)
              ..._table(theme, strings)
            else ...[
              _inWords(theme, strings),
              const SizedBox(height: 12),
              // The words above and the table say the same.
              ExcludeSemantics(child: _chart(theme, strings)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _inWords(ThemeData theme, StatisticsStrings strings) {
    final columns = widget.columns;
    var best = 0;
    for (final (i, column) in columns.indexed) {
      if (column.sales.amount > columns[best].sales.amount) {
        best = i;
      }
    }
    final (:name, tick: _, :sales) = columns[_chosen ?? best];
    return Text.rich(
      key: ValueKey('tavern_statistics_${widget.id}_words'),
      TextSpan(
        children: [
          TextSpan(
            text: strings.price(_money(sales.amount)),
            style: theme.textTheme.titleMedium,
          ),
          TextSpan(
            text:
                '  ${_chosen == null ? '${strings.best}: ' : ''}$name · '
                '${_count(strings, sales.orders)}',
          ),
        ],
      ),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  List<Widget> _table(ThemeData theme, StatisticsStrings strings) => [
    for (final (:name, tick: _, :sales) in widget.columns)
      if (sales != SalesDto.none)
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            // On two lines if one is too short, as with large text.
            child: Wrap(
              alignment: .spaceBetween,
              spacing: 12,
              children: [
                Text(name),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${_count(strings, sales.orders)}   ',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      TextSpan(
                        text: strings.price(_money(sales.amount)),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFeatures: const [.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
  ];

  /// How wide the widest text below the columns is, with some space around it.
  double _tickWidth(BuildContext context, TextStyle? style) {
    var widest = 0.0;
    for (final column in widget.columns) {
      final painter = TextPainter(
        text: TextSpan(text: column.tick, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = max(widest, painter.width);
      painter.dispose();
    }
    return widest + 8;
  }

  Widget _chart(ThemeData theme, StatisticsStrings strings) {
    final columns = widget.columns;
    final half = halfAxis(
      columns.map((column) => column.sales.amount).reduce(max),
    );
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tickWidth = _tickWidth(context, small);
    final ticks = [
      for (final (i, column) in columns.indexed)
        if (column.tick != null) i,
    ];
    // As high as a line of text, so that each amount is level with its line.
    final line = MediaQuery.textScalerOf(context).scale(16);
    return Row(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        SizedBox(
          height: 160 + line,
          child: Column(
            mainAxisAlignment: .spaceBetween,
            crossAxisAlignment: .end,
            children: [
              for (final amount in [half * 2, half, 0])
                SizedBox(
                  height: line,
                  child: Text(
                    strings.shortPrice(_money(amount)),
                    style: small,
                    softWrap: false,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slot = constraints.maxWidth / columns.length;
              // Leaves some out if they would run into each other.
              final apart = ticks.length < 2 ? 1 : ticks[1] - ticks.first;
              final step = max(1, (tickWidth / (apart * slot)).ceil());
              void choose(Offset at) => setState(
                () => _chosen = (at.dx / slot).floor().clamp(
                  0,
                  columns.length - 1,
                ),
              );
              return MouseRegion(
                onHover: (event) => choose(event.localPosition),
                onExit: (_) => setState(() => _chosen = null),
                child: GestureDetector(
                  key: ValueKey('tavern_statistics_${widget.id}_chart'),
                  behavior: .opaque,
                  onTapDown: (details) => choose(details.localPosition),
                  onHorizontalDragUpdate: (details) =>
                      choose(details.localPosition),
                  child: Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: line / 2),
                        child: CustomPaint(
                          size: Size(constraints.maxWidth, 160),
                          painter: _ColumnsPainter(
                            shares: [
                              for (final column in columns)
                                column.sales.amount / (half * 2),
                            ],
                            chosen: _chosen,
                            color: theme.colorScheme.primary,
                            lines: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                      SizedBox(
                        height: line,
                        child: Stack(
                          clipBehavior: .none, // The first one sticks out.
                          children: [
                            for (var t = 0; t < ticks.length; t += step)
                              Positioned(
                                // Wider than the column, and centered on it.
                                left: (ticks[t] + 0.5) * slot - tickWidth / 2,
                                width: tickWidth,
                                child: Text(
                                  columns[ticks[t]].tick!,
                                  style: small,
                                  textAlign: .center,
                                  softWrap: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ColumnsPainter extends CustomPainter {
  _ColumnsPainter({
    required this.shares,
    required this.chosen,
    required this.color,
    required this.lines,
  });

  /// How high each column is, from 0 to 1.
  final List<double> shares;
  final int? chosen;
  final Color color;
  final Color lines;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = lines
      ..strokeWidth = 1;
    for (final y in [0.0, size.height / 2, size.height]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    final slot = size.width / shares.length;
    final width = min(24, slot - 2).toDouble();
    for (final (i, share) in shares.indexed) {
      if (share <= 0) {
        continue;
      }
      // Something sold always shows, however little it was.
      final height = max(2, share * size.height).toDouble();
      final isFaded = chosen != null && chosen != i;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          (i + 0.5) * slot - width / 2,
          size.height - height,
          (i + 0.5) * slot + width / 2,
          size.height,
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        Paint()..color = isFaded ? color.withValues(alpha: 0.4) : color,
      );
    }
  }

  @override
  bool shouldRepaint(_ColumnsPainter oldDelegate) =>
      oldDelegate.chosen != chosen ||
      oldDelegate.color != color ||
      oldDelegate.lines != lines ||
      oldDelegate.shares != shares;
}
