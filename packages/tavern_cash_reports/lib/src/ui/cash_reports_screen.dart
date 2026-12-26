import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/cash_reports_cubit.dart';
import '../print/report_page.dart';
import 'cash_controls.dart';
import 'cash_strings.dart';
import 'count_dialog.dart';
import 'report_dialog.dart';

/// What there is to count, and earlier reports. Needs a [CashReportsCubit]
/// above it.
class CashReportsScreen extends StatefulWidget {
  /// Creates the screen for the person [ownId].
  const CashReportsScreen({
    required this.ownId,
    required this.venueName,
    required this.onPrint,
    super.key,
  });

  /// Who counts.
  final String ownId;

  /// The name on a printed report.
  final String venueName;

  /// Prints a page, or returns `false` if the browser does not allow it.
  final bool Function(String html) onPrint;

  @override
  State<CashReportsScreen> createState() => _CashReportsScreenState();
}

class _CashReportsScreenState extends State<CashReportsScreen> {
  /// What the person picked, or `null` for what fits.
  CashReportScope? _picked;
  bool _isLoadingMore = false;

  @override
  Widget build(BuildContext context) {
    final strings = CashStrings.of(context);
    final state = context.watch<CashReportsCubit>().state;
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          strings.title,
                          style: context.texts.heading,
                        ),
                      ),
                    ),
                    cashControl(
                      'refresh_button',
                      (key) => RealmIconButton(
                        key: key,
                        tooltip: strings.refresh,
                        icon: const Icon(RealmIcons.refresh),
                        onPressed: () => _refresh(strings),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...switch (state) {
                  CashReportsLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: RealmSpinner(semanticsLabel: strings.loading),
                      ),
                    ),
                  ],
                  CashReportsFailure(:final error) => [
                    const SizedBox(height: 32),
                    Text(strings.explain(error), textAlign: .center),
                    const SizedBox(height: 16),
                    Center(
                      child: cashControl(
                        'retry_button',
                        (key) => RealmButton(
                          key: key,
                          onPressed: context.read<CashReportsCubit>().load,
                          child: Text(strings.retry),
                        ),
                      ),
                    ),
                  ],
                  CashReportsReady() => [
                    _toCount(strings, state),
                    const SizedBox(height: 24),
                    ..._earlier(strings, state.past),
                  ],
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _toCount(CashStrings strings, CashReportsReady state) {
    final OpenTakingsDto(:own, :everyone) = state.open;
    final scope = _picked ?? (own == null ? .everyone : .own);
    final takings = state.open.of(scope);
    return RealmCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              header: true,
              child: Text(strings.toCount, style: context.texts.name),
            ),
            const SizedBox(height: 8),
            if (everyone == null)
              Text(strings.nothing)
            else ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final choice in CashReportScope.values)
                    cashControl(
                      'scope_${choice.name}',
                      (key) => RealmChip(
                        key: key,
                        selected: choice == scope,
                        onSelected: (_) => setState(() => _picked = choice),
                        child: Text(strings.scope(choice)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(strings.scopeHint(scope), style: context.texts.small),
              const SizedBox(height: 12),
              if (takings == null)
                Text(strings.nothing)
              else ...[
                AmountRow(
                  strings.cash,
                  strings.price(takings.cash),
                  id: 'open_cash',
                  isStrong: true,
                ),
                AmountRow(
                  strings.card,
                  strings.price(takings.card),
                  id: 'open_card',
                ),
                for (final (label, back) in strings.givenBack(
                  takings.cashBack,
                  takings.cardBack,
                ))
                  AmountRow(label, strings.price(back)),
                AmountRow(strings.payments, '${takings.payments}'),
                AmountRow(strings.span, strings.spanOf(takings)),
                if (scope == .everyone) ...[
                  const RealmDivider(space: 24),
                  PeopleTakings(takings, strings: strings),
                ],
                const SizedBox(height: 12),
                cashControl(
                  'count_button',
                  (key) => RealmButton(
                    key: key,
                    icon: const Icon(RealmIcons.coins),
                    child: Text(strings.count),
                    onPressed: () => _count(state, scope, takings),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _earlier(CashStrings strings, CashReportsDto past) => [
    Semantics(
      header: true,
      child: Text(strings.earlier, style: context.texts.name),
    ),
    const SizedBox(height: 8),
    if (past.reports.isEmpty) Text(strings.noReports),
    for (final report in past.reports)
      Semantics(
        key: ValueKey('report ${report.id}'),
        identifier: 'tavern_cash_report_${report.id}',
        child: RealmTile(
          key: ValueKey('tavern_cash_report_${report.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(
            '${strings.report(report.id)} · '
            '${report.displayName ?? strings.noName}',
          ),
          subtitle: Text(strings.time(report.createdAt)),
          trailing: Text(
            strings.differenceText(report.difference),
            style: context.texts.body.copyWith(
              color: report.difference.minorUnits == 0
                  ? null
                  : context.colors.danger,
            ),
          ),
          onPressed: () => _show(report),
        ),
      ),
    if (past.hasMore)
      Center(
        child: cashControl(
          'more_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: _isLoadingMore ? null : () => _loadMore(strings),
            child: Text(_isLoadingMore ? strings.loading : strings.more),
          ),
        ),
      ),
  ];

  Future<void> _count(
    CashReportsReady state,
    CashReportScope scope,
    TakingsDto takings,
  ) async {
    // A person's change usually stays the same. For the shared drawer, the last
    // report can be somebody else's, which only admins get.
    final last = state.past.reports
        .where(
          (r) =>
              scope == .own &&
              r.scope == .own &&
              r.accountId == widget.ownId &&
              r.takings.currencyCode == takings.currencyCode,
        )
        .firstOrNull;
    final report = await countCash(
      context,
      scope: scope,
      takings: takings,
      openingFloat: last?.openingFloat,
    );
    if (report != null && mounted) {
      setState(() => _picked = null);
      await _show(report);
    }
  }

  Future<void> _show(CashReportDto report) {
    final strings = CashStrings.of(context);
    final toasts = RealmToasts.of(context);
    return showCashReport(
      context,
      report,
      onPrint: () {
        final page = cashReportPage(
          report,
          venueName: widget.venueName,
          strings: strings,
        );
        if (!widget.onPrint(page)) {
          sayCashText(toasts, strings.cannotPrint);
        }
      },
    );
  }

  Future<void> _loadMore(CashStrings strings) async {
    final toasts = RealmToasts.of(context);
    setState(() => _isLoadingMore = true);
    final error = await context.read<CashReportsCubit>().loadMore();
    if (!mounted) {
      return;
    }
    setState(() => _isLoadingMore = false);
    if (error != null) {
      sayCashText(toasts, strings.explain(error));
    }
  }

  Future<void> _refresh(CashStrings strings) async {
    final toasts = RealmToasts.of(context);
    if (await context.read<CashReportsCubit>().refresh() case final error?) {
      sayCashText(toasts, strings.explain(error));
    }
  }
}
