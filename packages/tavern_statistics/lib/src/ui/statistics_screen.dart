import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/sales_period.dart';
import '../cubit/statistics_cubit.dart';
import 'sales_view.dart';
import 'statistics_controls.dart';
import 'statistics_strings.dart';
import 'till_sales_view.dart';
import 'till_strings.dart';

/// How much the venue sold in a day, a week or a month. Needs a
/// [StatisticsCubit] above it.
class StatisticsScreen extends StatefulWidget {
  /// Creates the screen.
  const StatisticsScreen({super.key, this.clock = DateTime.now});

  /// Tells the time at the venue.
  final DateTime Function() clock;

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  bool _showsTill = false;

  @override
  Widget build(BuildContext context) {
    final strings = StatisticsStrings.of(context);
    final state = context.watch<StatisticsCubit>().state;
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                _header(context, strings),
                const SizedBox(height: 8),
                _periodBar(context, strings, state.period),
                const SizedBox(height: 8),
                if (_showsTill || _hasTill(state)) ...[
                  _sourceSwitch(context),
                  const SizedBox(height: 8),
                ],
                ...switch (state) {
                  StatisticsLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: strings.loading,
                        ),
                      ),
                    ),
                  ],
                  StatisticsFailure(:final error) => [
                    const SizedBox(height: 32),
                    Text(strings.explain(error), textAlign: .center),
                    const SizedBox(height: 16),
                    Center(
                      child: statisticsControl(
                        'retry_button',
                        (key) => FilledButton(
                          key: key,
                          onPressed: context.read<StatisticsCubit>().load,
                          child: Text(strings.retry),
                        ),
                      ),
                    ),
                  ],
                  StatisticsReady(:final period, :final till) when _showsTill =>
                    [
                      TillSalesView(
                        period: period,
                        till: till,
                        today: SalesPeriod.dayOf(widget.clock()),
                      ),
                    ],
                  StatisticsReady(:final period, :final statistics) => [
                    SalesView(period: period, statistics: statistics),
                  ],
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Whether the venue has a till, or had one in this time.
  static bool _hasTill(StatisticsState state) => switch (state) {
    StatisticsReady(:final till?) =>
      till.isConnected || till.currencies.isNotEmpty,
    _ => false,
  };

  Widget _sourceSwitch(BuildContext context) {
    final strings = TillStrings.of(context);
    return Align(
      alignment: .centerLeft,
      child: SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          for (final (value, id, label) in [
            (false, 'from_tavern', strings.fromTavern),
            (true, 'from_till', strings.fromTill),
          ])
            ButtonSegment(
              value: value,
              label: Semantics(
                identifier: 'tavern_statistics_$id',
                child: Text(label, key: ValueKey('tavern_statistics_$id')),
              ),
            ),
        ],
        selected: {_showsTill},
        onSelectionChanged: (chosen) =>
            setState(() => _showsTill = chosen.single),
      ),
    );
  }

  Widget _header(BuildContext context, StatisticsStrings strings) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            strings.title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
      ),
      statisticsControl(
        'refresh_button',
        (key) => IconButton(
          key: key,
          tooltip: strings.refresh,
          icon: const Icon(Icons.refresh),
          onPressed: () => _refresh(context, strings),
        ),
      ),
    ],
  );

  Widget _periodBar(
    BuildContext context,
    StatisticsStrings strings,
    SalesPeriod period,
  ) {
    final cubit = context.read<StatisticsCubit>();
    final today = SalesPeriod.dayOf(widget.clock());
    final isCurrent = period.contains(today);
    void show(SalesPeriod period) => unawaited(cubit.show(period));
    return Wrap(
      alignment: .spaceBetween,
      crossAxisAlignment: .center,
      spacing: 16,
      runSpacing: 8,
      children: [
        SegmentedButton<PeriodLength>(
          showSelectedIcon: false,
          segments: [
            for (final MapEntry(:key, :value) in strings.lengths.entries)
              ButtonSegment(
                value: key,
                label: Semantics(
                  identifier: 'tavern_statistics_${key.name}',
                  child: Text(
                    value,
                    key: ValueKey('tavern_statistics_${key.name}'),
                  ),
                ),
              ),
          ],
          selected: {period.length},
          // Today if it was shown, and otherwise the first of the days.
          onSelectionChanged: (chosen) => show(
            SalesPeriod(chosen.single, isCurrent ? today : period.firstDay),
          ),
        ),
        Row(
          mainAxisSize: .min,
          children: [
            statisticsControl(
              'previous_button',
              (key) => IconButton(
                key: key,
                tooltip: strings.previous,
                icon: const Icon(Icons.chevron_left),
                onPressed: () => show(period.previous),
              ),
            ),
            Flexible(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  strings.periodName(period),
                  key: const ValueKey('tavern_statistics_period'),
                  textAlign: .center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            statisticsControl(
              'next_button',
              (key) => IconButton(
                key: key,
                tooltip: strings.next,
                icon: const Icon(Icons.chevron_right),
                // Nothing is sold in the future.
                onPressed: isCurrent || period.firstDay.isAfter(today)
                    ? null
                    : () => show(period.next),
              ),
            ),
            if (!isCurrent)
              statisticsControl(
                'now_button',
                (key) => TextButton(
                  key: key,
                  onPressed: () => show(SalesPeriod(period.length, today)),
                  child: Text(strings.now),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _refresh(BuildContext context, StatisticsStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await context.read<StatisticsCubit>().refresh() case final error?) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(strings.explain(error))));
    }
  }
}
