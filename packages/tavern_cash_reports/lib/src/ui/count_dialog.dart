import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/cash_reports_cubit.dart';
import 'cash_controls.dart';
import 'cash_strings.dart';

/// Asks what cash there is, and hands it in. Returns the report, or `null` if
/// there is none.
///
/// Needs a [CashReportsCubit] above [context]. The form starts with
/// [openingFloat], if there is one.
Future<CashReportDto?> countCash(
  BuildContext context, {
  required CashReportScope scope,
  required TakingsDto takings,
  required Money? openingFloat,
}) {
  final cubit = context.read<CashReportsCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: _CountDialog(
        scope: scope,
        takings: takings,
        openingFloat: openingFloat,
      ),
    ),
  );
}

class _CountDialog extends StatefulWidget {
  const _CountDialog({
    required this.scope,
    required this.takings,
    required this.openingFloat,
  });

  final CashReportScope scope;
  final TakingsDto takings;
  final Money? openingFloat;

  @override
  State<_CountDialog> createState() => _CountDialogState();
}

class _CountDialogState extends State<_CountDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _float = TextEditingController(
    text: widget.openingFloat?.decimalText,
  );
  final _counted = TextEditingController();
  final _note = TextEditingController();
  late final Map<int, TextEditingController> _pieces = {
    for (final piece in cashPieces(widget.takings.currencyCode))
      piece: TextEditingController(),
  };

  /// What the person sees, and hands in.
  late TakingsDto _takings = widget.takings;
  bool _byPieces = false;
  bool _isBusy = false;
  String? _problem;

  /// Whether another report has all these payments by now.
  bool _isGone = false;

  @override
  void dispose() {
    for (final field in [_float, _counted, _note, ..._pieces.values]) {
      field.dispose();
    }
    super.dispose();
  }

  Money _money(int minorUnits) =>
      Money(minorUnits: minorUnits, currencyCode: widget.takings.currencyCode);

  Money? _parse(String text) =>
      switch (Money.tryParse(text, currencyCode: widget.takings.currencyCode)) {
        final money? when isCashAmount(money) => money,
        _ => null,
      };

  /// How many of one piece there are. An empty field is none.
  static int? _parseCount(String text) => switch (text.trim()) {
    '' => 0,
    final typed => _count.hasMatch(typed) ? int.parse(typed) : null,
  };

  static final _count = RegExp(r'^\d{1,5}$');

  bool get _hasPieces => _pieces.values.any((f) => f.text.trim().isNotEmpty);

  /// All the cash that is typed, or `null` while something is wrong.
  Money? get _countedMoney {
    if (!_byPieces) {
      return _parse(_counted.text);
    }
    return _hasPieces ? _sumOfPieces : null; // Or nobody has counted yet.
  }

  Money? get _sumOfPieces {
    var sum = 0;
    for (final MapEntry(key: piece, value: field) in _pieces.entries) {
      final count = _parseCount(field.text);
      if (count == null) {
        return null;
      }
      sum += piece * count;
    }
    return _money(sum);
  }

  void _switchMode(bool byPieces) => setState(() {
    if (!byPieces && _hasPieces) {
      _counted.text = _countedMoney?.decimalText ?? _counted.text;
    } else if (_countedMoney case final typed?) {
      // Pieces that no longer add up to the total would replace it later.
      if (typed != _sumOfPieces) {
        for (final field in _pieces.values) {
          field.clear();
        }
      }
    }
    _byPieces = byPieces;
  });

  Future<void> _save(CashStrings strings) async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    final counted = _countedMoney;
    if (counted == null) {
      setState(() => _problem = strings.noPieces);
      return;
    }
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    final cubit = context.read<CashReportsCubit>();
    final note = _note.text.trim();
    final result = await cubit.save(
      SaveCashReportRequest(
        scope: widget.scope,
        lastPaymentId: _takings.lastPaymentId,
        payments: _takings.payments,
        cash: _takings.cash,
        card: _takings.card,
        openingFloat: _parse(_float.text)!,
        counted: counted,
        note: note.isEmpty ? null : note,
      ),
    );
    if (!mounted) {
      return;
    }
    final error = result.errorOrNull;
    final isRefused = switch (error?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    if (error == null || isRefused) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context, result.valueOrNull);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _problem = _compare(cubit.state, error, strings);
    });
  }

  /// Takes over what waits to be counted in [state], after the server has
  /// answered with [error] or not at all. Returns what to tell the person.
  String _compare(CashReportsState state, ApiError error, CashStrings strings) {
    if (state is! CashReportsReady) {
      // The amounts here may be out of date, and the server checks them again.
      return strings.explain(state is CashReportsFailure ? state.error : error);
    }
    final now = state.open.of(widget.scope);
    if (now == _takings) {
      return strings.explain(error);
    }
    final isReported = state.past.reports.any(
      (r) =>
          r.scope == widget.scope &&
          r.takings.lastPaymentId == _takings.lastPaymentId &&
          r.takings.payments == _takings.payments &&
          r.takings.cash == _takings.cash &&
          r.takings.card == _takings.card,
    );
    // Perhaps in the very report whose answer got lost. What waits now is new,
    // so what is typed here has nothing to do with it.
    if (isReported ||
        now == null ||
        now.currencyCode != _takings.currencyCode ||
        now.firstAt.isAfter(_takings.lastAt)) {
      _isGone = true;
      return strings.alreadyCounted;
    }
    _takings = now;
    return strings.changed;
  }

  @override
  Widget build(BuildContext context) {
    final strings = CashStrings.of(context);
    final float = _parse(_float.text);
    final counted = _countedMoney;
    final expected = float == null ? null : float + _takings.cash;
    final difference = expected == null || counted == null
        ? null
        : counted - expected;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_cash_count_dialog'),
        scrollable: true,
        title: Text(strings.count),
        content: SizedBox(
          width: 440,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy || _isGone,
              child: AbsorbPointer(
                absorbing: _isBusy || _isGone,
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: [
                    Text(
                      strings.scope(widget.scope),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    _amountField('float_field', strings.openingFloat, _float),
                    if (_pieces.isNotEmpty)
                      cashControl(
                        'pieces_switch',
                        (key) => SwitchListTile(
                          key: key,
                          contentPadding: EdgeInsets.zero,
                          title: Text(strings.byPieces),
                          value: _byPieces,
                          onChanged: _switchMode,
                        ),
                      ),
                    if (_byPieces)
                      _pieceFields(strings)
                    else
                      _amountField('counted_field', strings.counted, _counted),
                    Column(
                      children: [
                        AmountRow(
                          strings.cash,
                          strings.price(_takings.cash),
                          id: 'dialog_cash',
                        ),
                        AmountRow(
                          strings.card,
                          strings.price(_takings.card),
                          id: 'dialog_card',
                        ),
                        for (final (label, back) in strings.givenBack(
                          _takings.cashBack,
                          _takings.cardBack,
                        ))
                          AmountRow(label, strings.price(back)),
                        AmountRow(
                          strings.expected,
                          expected == null ? '–' : strings.price(expected),
                          id: 'expected',
                        ),
                        if (_byPieces)
                          AmountRow(
                            strings.counted,
                            counted == null ? '–' : strings.price(counted),
                            id: 'pieces_sum',
                          ),
                        AmountRow(
                          strings.difference,
                          difference == null
                              ? '–'
                              : strings.differenceText(difference),
                          id: 'difference',
                          isStrong: true,
                          isWrong: (difference?.minorUnits ?? 0) != 0,
                        ),
                      ],
                    ),
                    cashControl(
                      'note_field',
                      (key) => TextFormField(
                        key: key,
                        controller: _note,
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          labelText: strings.note,
                          helperText: strings.noteHint,
                          errorMaxLines: 3,
                        ),
                        validator: (text) =>
                            (text ?? '').trim().isEmpty ||
                                normalizeCashReportNote(text!) != null
                            ? null
                            : strings.invalidNote,
                      ),
                    ),
                    Text(strings.cannotUndo),
                    if (_problem case final problem?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          problem,
                          key: const ValueKey('tavern_cash_problem'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          cashControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(_isGone ? strings.close : strings.cancel),
            ),
          ),
          cashControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy || _isGone ? null : () => _save(strings),
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }

  Widget _amountField(
    String id,
    String label,
    TextEditingController controller,
  ) => cashControl(
    id,
    (key) => TextFormField(
      key: key,
      controller: controller,
      keyboardType: const .numberWithOptions(decimal: true),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        suffixText: widget.takings.currencyCode,
        errorMaxLines: 3,
      ),
      onChanged: (_) => setState(() {}),
      validator: (text) => _parse(text ?? '') == null
          ? CashStrings.of(context).invalidAmount
          : null,
    ),
  );

  Widget _pieceFields(CashStrings strings) => Semantics(
    container: true,
    label: strings.pieces,
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final MapEntry(key: piece, value: field) in _pieces.entries)
          SizedBox(
            width: 120,
            child: cashControl(
              'piece_$piece',
              (key) => TextFormField(
                key: key,
                controller: field,
                keyboardType: .number,
                inputFormatters: [LengthLimitingTextInputFormatter(5)],
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: '${strings.price(_money(piece))} ×',
                  floatingLabelBehavior: .always,
                  hintText: '0',
                  errorMaxLines: 2,
                ),
                onChanged: (_) => setState(() {}),
                validator: (text) => _parseCount(text ?? '') == null
                    ? strings.invalidCount
                    : null,
              ),
            ),
          ),
      ],
    ),
  );
}
