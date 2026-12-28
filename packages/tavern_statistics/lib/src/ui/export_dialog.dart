import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/sales_export_cubit.dart';
import '../cubit/sales_period.dart';
import '../files/accountant_files.dart';
import 'export_strings.dart';
import 'statistics_controls.dart';
import 'statistics_strings.dart';

/// Lets the person save the numbers of [period] as files. Closes what [create]
/// makes.
Future<void> showExportDialog(
  BuildContext context, {
  required SalesPeriod period,
  required DateTime today,
  required SalesExportCubit Function() create,
}) => showRealmDialog<void>(
  context: context,
  builder: (_) => BlocProvider(
    create: (_) => create(),
    child: _ExportDialog(period: period, today: today),
  ),
);

class _ExportDialog extends StatelessWidget {
  const _ExportDialog({required this.period, required this.today});

  final SalesPeriod period;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final strings = ExportStrings.of(context);
    final state = context.watch<SalesExportCubit>().state;
    final files = AccountantFiles(
      strings: strings,
      period: period,
      today: today,
    );
    return RealmDialog(
      key: const ValueKey('tavern_statistics_export_dialog'),
      title: Text(strings.title),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Text(
            StatisticsStrings.of(context).periodName(period),
            style: context.texts.name,
          ),
          Text(strings.hint),
          if (period.contains(today))
            Text(
              strings.notOver,
              key: const ValueKey('tavern_statistics_export_not_over'),
            ),
          for (final MapEntry(key: kind, value: (title, content, _))
              in strings.kinds.entries)
            statisticsControl(
              'export_${kind.name}',
              (key) => RealmTile(
                key: key,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                leading: const Icon(RealmIcons.download),
                title: Text(title),
                subtitle: Text(content),
                isEnabled: state is! ExportLoading,
                onPressed: () => unawaited(
                  context.read<SalesExportCubit>().download(kind, files),
                ),
              ),
            ),
          if (state is ExportLoading)
            RealmProgressBar(semanticsLabel: strings.loading),
          Semantics(liveRegion: true, child: _notice(context, strings, state)),
        ],
      ),
      actions: [
        statisticsControl(
          'export_close_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
        ),
      ],
    );
  }

  static Widget _notice(
    BuildContext context,
    ExportStrings strings,
    SalesExportState state,
  ) {
    final (text, isProblem) = switch (state) {
      ExportIdle() || ExportLoading() => (null, false),
      ExportSaved(:final name) => ('${strings.saved} $name', false),
      ExportEmpty() => (strings.empty, false),
      ExportNotSaved() => (strings.notSaved, true),
      ExportFailure(:final error) => (strings.explain(error), true),
    };
    return text == null
        ? const SizedBox.shrink()
        : Text(
            text,
            key: const ValueKey('tavern_statistics_export_notice'),
            style: isProblem ? TextStyle(color: context.colors.danger) : null,
          );
  }
}
