import 'package:realm_protocol/realm_protocol.dart';

import 'fiscal.dart';

/// `GET /api/v1/fiscal/receipts`: the receipts that staff may have to look at.
/// This and the next two are for everyone who works here.
const getFiscalReceipts = Endpoint<EmptyPayload, FiscalReceiptsDto>.get(
  '/api/v1/fiscal/receipts',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: FiscalReceiptsDto.fromJson,
  encodeResponse: _encodeReceipts,
);

/// `POST /api/v1/fiscal/retry`: sends a bill to the till again.
const retryFiscalReceipt =
    Endpoint<RetryFiscalReceiptRequest, EmptyPayload>.post(
      '/api/v1/fiscal/retry',
      decodeRequest: RetryFiscalReceiptRequest.fromJson,
      encodeRequest: _encodeRetry,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `POST /api/v1/fiscal/by-hand`: says that staff have made the receipt.
const finishFiscalReceiptByHand =
    Endpoint<FiscalReceiptByHandRequest, EmptyPayload>.post(
      '/api/v1/fiscal/by-hand',
      decodeRequest: FiscalReceiptByHandRequest.fromJson,
      encodeRequest: _encodeByHand,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `POST /api/v1/fiscal/corrected`: says that staff have made a correction in
/// the till. Saying it again is a success.
const finishFiscalCorrection =
    Endpoint<FinishFiscalCorrectionRequest, EmptyPayload>.post(
      '/api/v1/fiscal/corrected',
      decodeRequest: FinishFiscalCorrectionRequest.fromJson,
      encodeRequest: _encodeCorrected,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `GET /api/v1/fiscal/setup`: the settings, and what the till offers. This and
/// the next need an admin who has confirmed their password.
const getFiscalSetup = Endpoint<EmptyPayload, FiscalSetupDto>.get(
  '/api/v1/fiscal/setup',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: FiscalSetupDto.fromJson,
  encodeResponse: _encodeSetup,
);

/// `POST /api/v1/fiscal/settings`: replaces all settings.
const saveFiscalSettings =
    Endpoint<SaveFiscalSettingsRequest, EmptyPayload>.post(
      '/api/v1/fiscal/settings',
      decodeRequest: SaveFiscalSettingsRequest.fromJson,
      encodeRequest: _encodeSettings,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeReceipts(FiscalReceiptsDto value) => value.toJson();

Map<String, Object?> _encodeRetry(RetryFiscalReceiptRequest value) =>
    value.toJson();

Map<String, Object?> _encodeByHand(FiscalReceiptByHandRequest value) =>
    value.toJson();

Map<String, Object?> _encodeSetup(FiscalSetupDto value) => value.toJson();

Map<String, Object?> _encodeSettings(SaveFiscalSettingsRequest value) =>
    value.toJson();

Map<String, Object?> _encodeCorrected(FinishFiscalCorrectionRequest value) =>
    value.toJson();
