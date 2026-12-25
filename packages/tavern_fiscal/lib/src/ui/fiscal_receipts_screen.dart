import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/fiscal_receipts_cubit.dart';
import 'fiscal_strings.dart';

/// The fiscal receipts of the latest bills, and what staff have to do.
///
/// Needs a [FiscalReceiptsCubit] above it.
class FiscalReceiptsScreen extends StatelessWidget {
  /// Creates the screen.
  const FiscalReceiptsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = FiscalStrings.of(context);
    final cubit = context.watch<FiscalReceiptsCubit>();
    return switch (cubit.state) {
      FiscalReceiptsLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: strings.loading),
      ),
      FiscalReceiptsFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            Semantics(
              identifier: 'tavern_fiscal_reload',
              child: FilledButton(
                key: const ValueKey('tavern_fiscal_reload'),
                onPressed: cubit.refresh,
                child: Text(strings.tryAgain),
              ),
            ),
          ],
        ),
      ),
      final FiscalReceiptsReady state => _Receipts(state),
    };
  }
}

class _Receipts extends StatelessWidget {
  const _Receipts(this.state);

  final FiscalReceiptsReady state;

  @override
  Widget build(BuildContext context) {
    final strings = FiscalStrings.of(context);
    final texts = Theme.of(context).textTheme;
    final FiscalReceiptsDto(:isOn, :receipts, :corrections) = state.all;
    final groups = [
      (strings.waitsForYou, receipts.where((r) => r.needsStaff)),
      (strings.underWay, receipts.where((r) => !r.needsStaff && !r.isFinished)),
      (strings.finished, receipts.where((r) => r.isFinished)),
    ];
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                Semantics(
                  header: true,
                  child: Text(strings.title, style: texts.headlineSmall),
                ),
                if (state.isOutdated)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      strings.outdated,
                      key: const ValueKey('tavern_fiscal_outdated'),
                    ),
                  ),
                if (!isOn)
                  Text(strings.off, key: const ValueKey('tavern_fiscal_off')),
                if (isOn && receipts.isEmpty && corrections.isEmpty)
                  Text(strings.empty),
                if (corrections.isNotEmpty) ...[
                  Semantics(
                    header: true,
                    child: Text(strings.toCorrect, style: texts.titleMedium),
                  ),
                  for (final correction in corrections)
                    _CorrectionCard(
                      key: ValueKey(
                        'tavern_fiscal_correction_${correction.id}',
                      ),
                      correction: correction,
                      isBusy: state.busy.contains(
                        FiscalReceiptsReady.correctionKey(correction),
                      ),
                    ),
                ],
                for (final (title, group) in groups)
                  if (group.isNotEmpty) ...[
                    Semantics(
                      header: true,
                      child: Text(title, style: texts.titleMedium),
                    ),
                    for (final receipt in group)
                      _ReceiptCard(
                        key: ValueKey('tavern_fiscal_${receipt.billId}'),
                        receipt: receipt,
                        isBusy: state.busy.contains(receipt.billId),
                      ),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CorrectionCard extends StatelessWidget {
  const _CorrectionCard({
    required this.correction,
    required this.isBusy,
    super.key,
  });

  final FiscalCorrectionDto correction;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final strings = FiscalStrings.of(context);
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final FiscalCorrectionDto(:id, :kind, :billId, :officeCode) = correction;
    return Card.outlined(
      margin: .zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Text(
                    strings.place(
                      correction.tableName,
                      isTakeaway: correction.isTakeaway,
                    ),
                    style: textTheme.titleMedium,
                  ),
                ),
                Text(
                  strings.price(correction.amount),
                  style: textTheme.titleMedium,
                ),
              ],
            ),
            Text(_time(correction.createdAt)),
            Text(
              strings.correction(kind),
              style: TextStyle(color: colorScheme.error),
            ),
            Text(
              [
                strings.comment(billId),
                if (officeCode != null)
                  strings.officeCode(officeCode)
                else if (kind == .undo)
                  strings.notTheNewer,
              ].join('\n'),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                identifier: 'tavern_fiscal_corrected_$id',
                child: OutlinedButton(
                  key: ValueKey('tavern_fiscal_corrected_$id'),
                  onPressed: isBusy ? null : () => _finish(context),
                  child: Text(strings.corrected),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _finish(BuildContext context) async {
    final strings = FiscalStrings.of(context);
    final cubit = context.read<FiscalReceiptsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    if (await _confirm(
      context,
      title: strings.correctedTitle,
      text: strings.correctedText,
      yes: strings.corrected,
    )) {
      _tell(messenger, strings, await cubit.finishCorrection(correction));
    }
  }
}

/// Such as `2026-12-24 18:05`.
String _time(DateTime time) =>
    time.toLocal().toIso8601String().substring(0, 16).replaceFirst('T', ' ');

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.receipt, required this.isBusy, super.key});

  final FiscalReceiptDto receipt;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final strings = FiscalStrings.of(context);
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final FiscalReceiptDto(:total, :status, :problem, :detail) = receipt;
    return Card.outlined(
      margin: .zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Text(
                    strings.place(
                      receipt.tableName,
                      isTakeaway: receipt.isTakeaway,
                    ),
                    style: textTheme.titleMedium,
                  ),
                ),
                Text(strings.price(total), style: textTheme.titleMedium),
              ],
            ),
            Text(
              '${_time(receipt.closedAt)}'
              '${receipt.needsStaff ? '' : ' · ${strings.status(status)}'}',
            ),
            if (problem != null)
              Text(
                [
                  strings.problem(problem),
                  // Those are ids, which say nothing to staff.
                  if (problem != .articles) ?detail,
                ].join('\n'),
                style: TextStyle(
                  color: receipt.needsStaff ? colorScheme.error : null,
                ),
              ),
            if (receipt.needsStaff ||
                (problem != null && (status == .queued || status == .created)))
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _button(
                    'retry',
                    receipt.needsStaff ? strings.send : strings.sooner,
                    isBusy ? null : () => _retry(context),
                  ),
                  _button(
                    'by_hand',
                    strings.done,
                    isBusy ? null : () => _finish(context),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(String action, String label, VoidCallback? onPressed) {
    final id = 'tavern_fiscal_${action}_${receipt.billId}';
    return Semantics(
      identifier: id,
      child: OutlinedButton(
        key: ValueKey(id),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }

  Future<void> _retry(BuildContext context) async {
    final strings = FiscalStrings.of(context);
    final cubit = context.read<FiscalReceiptsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final mayBeInTill = receipt.problem == .unclear;
    if (mayBeInTill &&
        !await _confirm(
          context,
          title: strings.notThereTitle,
          text: strings.notThereText,
          yes: strings.notThere,
        )) {
      return;
    }
    // The receipt as it was on the screen, whatever has come in since.
    final error = await cubit.retry(receipt, isNotInTill: mayBeInTill);
    _tell(messenger, strings, error);
  }

  Future<void> _finish(BuildContext context) async {
    final strings = FiscalStrings.of(context);
    final cubit = context.read<FiscalReceiptsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    if (await _confirm(
      context,
      title: strings.doneTitle,
      text: receipt.status == .created ? strings.doneInTill : strings.doneText,
      yes: strings.doneConfirm,
    )) {
      _tell(messenger, strings, await cubit.finishByHand(receipt));
    }
  }
}

void _tell(
  ScaffoldMessengerState messenger,
  FiscalStrings strings,
  ApiError? error,
) {
  if (error != null && messenger.mounted) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(strings.explain(error))));
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('tavern_fiscal_dialog'),
        scrollable: true,
        title: Text(title),
        content: Text(text),
        actions: [
          Semantics(
            identifier: 'tavern_fiscal_cancel',
            child: TextButton(
              key: const ValueKey('tavern_fiscal_cancel'),
              onPressed: () => Navigator.pop(context, false),
              child: Text(FiscalStrings.of(context).cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_fiscal_confirm',
            child: FilledButton(
              key: const ValueKey('tavern_fiscal_confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ),
        ],
      ),
    ) ??
    false;
