import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What staff do with fiscal receipts, and how admins set the till up.
abstract interface class FiscalRepository {
  /// Fetches the receipts that staff may have to look at.
  Future<ApiResult<FiscalReceiptsDto>> receipts();

  /// Sends a receipt to the till again.
  Future<ApiResult<void>> retry(RetryFiscalReceiptRequest request);

  /// Stops sending a bill, because staff take care of it in the till.
  Future<ApiResult<void>> finishByHand(FiscalReceiptByHandRequest request);

  /// Says that staff have made the correction [id] in the till.
  Future<ApiResult<void>> finishCorrection(int id);

  /// Fetches the settings, and what the till offers.
  Future<ApiResult<FiscalSetupDto>> setup();

  /// Fetches the menu, to give each item its article in the till.
  Future<ApiResult<MenuDto>> menu();

  /// Replaces the settings, unless another admin has changed them meanwhile.
  Future<ApiResult<void>> save(SaveFiscalSettingsRequest request);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiFiscalRepository implements FiscalRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiFiscalRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<FiscalReceiptsDto>> receipts() =>
      _api.call(getFiscalReceipts, const EmptyPayload());

  @override
  Future<ApiResult<void>> retry(RetryFiscalReceiptRequest request) =>
      _api.call(retryFiscalReceipt, request);

  @override
  Future<ApiResult<void>> finishByHand(FiscalReceiptByHandRequest request) =>
      _api.call(finishFiscalReceiptByHand, request);

  @override
  Future<ApiResult<void>> finishCorrection(int id) =>
      _api.call(finishFiscalCorrection, FinishFiscalCorrectionRequest(id));

  @override
  Future<ApiResult<FiscalSetupDto>> setup() =>
      _api.call(getFiscalSetup, const EmptyPayload());

  @override
  Future<ApiResult<MenuDto>> menu() => _api.call(getMenu, const EmptyPayload());

  @override
  Future<ApiResult<void>> save(SaveFiscalSettingsRequest request) =>
      _api.call(saveFiscalSettings, request);

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps everything in memory. For tests and previews.
class FakeFiscalRepository implements FiscalRepository {
  /// Creates a fake with these receipts and this setup.
  FakeFiscalRepository({
    this.isOn = true,
    this.all = const [],
    this.corrections = const [],
    FiscalSetupDto? setup,
    MenuDto? menu,
  }) : currentSetup =
           setup ??
           FiscalSetupDto(
             settings: FiscalSettingsDto(
               isOn: false,
               cashMethodId: null,
               cardMethodId: null,
               articleIds: const {},
             ),
             articles: const [],
             paymentMethods: const [],
           ),
       currentMenu = menu ?? MenuDto(categories: const []);

  /// Whether the till makes receipts now.
  bool isOn;

  /// The receipts as they are now.
  List<FiscalReceiptDto> all;

  /// What staff still have to correct in the till.
  List<FiscalCorrectionDto> corrections;

  /// The settings as they are now, and what the till offers.
  FiscalSetupDto currentSetup;

  /// The menu.
  MenuDto currentMenu;

  /// The errors for the next calls, whatever they are. Nothing happens then.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// Every retry that the app has sent.
  final List<RetryFiscalReceiptRequest> retries = [];

  /// Every bill that staff have taken over.
  final List<FiscalReceiptByHandRequest> byHand = [];

  /// Every change of the settings that the app has sent, the latest last.
  final List<SaveFiscalSettingsRequest> saved = [];

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Says that receipts have changed, as the server does.
  void sayChanged([String type = fiscalChangedEvent]) => say(
    LiveReceived(
      LiveEvent(type: type, eventId: '1', occurredAt: DateTime.now()),
    ),
  );

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  void _set(String billId, FiscalStatus status) => all = [
    for (final receipt in all)
      if (receipt.billId == billId)
        FiscalReceiptDto(
          billId: billId,
          version: receipt.version + 1,
          tableName: receipt.tableName,
          isTakeaway: receipt.isTakeaway,
          total: receipt.total,
          closedAt: receipt.closedAt,
          status: status,
        )
      else
        receipt,
  ];

  @override
  Future<ApiResult<FiscalReceiptsDto>> receipts() => _answer(
    () =>
        FiscalReceiptsDto(isOn: isOn, receipts: all, corrections: corrections),
  );

  @override
  Future<ApiResult<void>> finishCorrection(int id) => _answer(() {
    corrections = [
      for (final other in corrections)
        if (other.id != id) other,
    ];
  });

  @override
  Future<ApiResult<void>> retry(RetryFiscalReceiptRequest request) =>
      _answer(() {
        retries.add(request);
        _set(request.billId, .queued);
      });

  @override
  Future<ApiResult<void>> finishByHand(FiscalReceiptByHandRequest request) =>
      _answer(() {
        byHand.add(request);
        _set(request.billId, .byHand);
      });

  @override
  Future<ApiResult<FiscalSetupDto>> setup() => _answer(() => currentSetup);

  @override
  Future<ApiResult<MenuDto>> menu() => _answer(() => currentMenu);

  @override
  Future<ApiResult<void>> save(SaveFiscalSettingsRequest request) =>
      _answer(() {
        saved.add(request);
        currentSetup = currentSetup.withSettings(request.settings);
      });

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
