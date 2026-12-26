import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../pos_fiscal_provider.dart';
import '../repositories/fiscal_repository.dart';

/// Shows staff the fiscal receipts, and lets admins set the till up.
class FiscalService(
  final FiscalRepository _receipts, {

  /// The venue's till, or `null` if there is no key for one.
  required final Future<PosFiscalProvider?> Function() _till,

  /// The last day with sales that was read from the till.
  required final Future<DateTime?> Function() _lastSalesDay,

  /// Called when a receipt has moved on, such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// The receipts that staff may have to look at.
  Future<FiscalReceiptsDto> receipts() => _receipts.receipts();

  /// Sends a receipt again, for the staff member [accountId].
  Future<ApiResult<void>> retry(
    RetryFiscalReceiptRequest request, {
    required String accountId,
  }) async => _announced(await _receipts.retry(request, accountId: accountId));

  /// Stops sending a bill that the staff member [accountId] takes care of.
  Future<ApiResult<void>> finishByHand(
    FiscalReceiptByHandRequest request, {
    required String accountId,
  }) async =>
      _announced(await _receipts.finishByHand(request, accountId: accountId));

  /// Notes that [accountId] has made a correction in the till.
  Future<ApiResult<void>> finishCorrection(
    FinishFiscalCorrectionRequest request, {
    required String accountId,
  }) async => _announced(
    await _receipts.finishCorrection(request.id, accountId: accountId),
  );

  ApiResult<void> _announced(ApiResult<void> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }

  /// The settings, and what the till offers.
  Future<FiscalSetupDto> setup() async {
    final settings = await _receipts.settings();
    final lastSalesDay = await _lastSalesDay();
    FiscalSetupDto without(FiscalProblem problem) => FiscalSetupDto(
      settings: settings,
      articles: const [],
      paymentMethods: const [],
      problem: problem,
      lastSalesDay: lastSalesDay,
    );
    final till = await _till();
    if (till == null) {
      return without(.credentials);
    }
    try {
      return FiscalSetupDto(
        settings: settings,
        articles: _choices(await till.articles()),
        paymentMethods: _choices(await till.paymentMethods()),
        lastSalesDay: lastSalesDay,
      );
    } on FiscalAccessDenied {
      return without(.credentials);
    } on FiscalException {
      return without(.unavailable);
    }
  }

  /// Without doubles, and without ids that cannot be saved.
  static List<TillEntryDto> _choices(List<TillEntry> entries) => [
    ...{
      for (final TillEntry(:id, :name) in entries)
        if (_id.hasMatch(id)) id: TillEntryDto(id: id, name: name),
    }.values,
  ];

  /// Replaces the settings. The account [by] does it.
  Future<ApiResult<void>> save(
    SaveFiscalSettingsRequest request, {
    required String by,
  }) async {
    final settings = request.settings;
    final ids = [
      ?settings.cashMethodId,
      ?settings.cardMethodId,
      ?settings.onlineMethodId,
      ...settings.articleIds.values,
    ];
    if (!ids.every(_id.hasMatch) ||
        // Postgres has no such character.
        settings.articleIds.keys.any((item) => item.contains('\u0000'))) {
      return Err(_invalidId);
    }
    if (settings.isOn && await _till() == null) {
      return Err(_noKey);
    }
    return _announced(
      await _receipts.save(settings, before: request.before, by: by),
    );
  }

  /// As in the database.
  static final _id = RegExp(r'^[!-~]{1,64}$');
}

final _invalidId = ApiError(
  code: .validationFailed,
  message: 'This cannot be an id of the till.',
  fieldErrors: const {'id': 'invalid'},
);
final _noKey = ApiError(
  code: .conflict,
  message: 'There is no key for the till.',
  fieldErrors: const {'key': 'missing'},
);
