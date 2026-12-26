import 'package:realm_protocol/realm_protocol.dart';

import 'bill_discounts.dart';
import 'bills.dart';
import 'paid_bills.dart';

/// `GET /api/v1/bills/open`: every bill that is not paid yet. This and all
/// below are for everyone who is signed in.
const getOpenBills = Endpoint<EmptyPayload, OpenBillsDto>.get(
  '/api/v1/bills/open',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OpenBillsDto.fromJson,
  encodeResponse: _encodeBills,
);

/// `POST /api/v1/bills/pay`: records money that a guest has paid.
///
/// A `conflict` means that less than this is due, because the bill has changed
/// or somebody else has closed it. Nothing is recorded then. A payment that was
/// recorded before is a success, also if the bill is closed by now, unless
/// somebody has undone it: then `key` is `undone`. A `notFound` can mean that the
/// bill has become one with that of another table.
///
/// Every refusal has field errors. An error without them can come from a proxy,
/// so it says nothing about the payment: send that again with the same key.
const recordPayment = Endpoint<RecordPaymentRequest, EmptyPayload>.post(
  '/api/v1/bills/pay',
  decodeRequest: RecordPaymentRequest.fromJson,
  encodeRequest: _encodePayment,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/bills/move`: moves a bill to another table. If that has an
/// open bill, the two become one.
///
/// A `conflict` names the reason in its field errors: `payments` if both have
/// part payments, so one of them has to be paid first, or `bill` if the other
/// one has another currency. A `notFound` can mean that it has moved already.
const moveBill = Endpoint<MoveToTableRequest, EmptyPayload>.post(
  '/api/v1/bills/move',
  decodeRequest: MoveToTableRequest.fromJson,
  encodeRequest: _encodeMove,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/bills/move-order`: moves one order to another table's bill.
///
/// A `conflict` names the reason in its field errors: `payments` if the guests
/// have already paid more than what would stay on the bill, or `bill` if the
/// other table's bill has another currency.
const moveOrder = Endpoint<MoveToTableRequest, EmptyPayload>.post(
  '/api/v1/bills/move-order',
  decodeRequest: MoveToTableRequest.fromJson,
  encodeRequest: _encodeMove,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/bills/money-back`: says that a guest has got back what they
/// paid online for nothing. Saying it again is a success.
const finishMoneyBack = Endpoint<FinishMoneyBackRequest, EmptyPayload>.post(
  '/api/v1/bills/money-back',
  decodeRequest: FinishMoneyBackRequest.fromJson,
  encodeRequest: _encodeMoneyBack,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/bills/undo-payment`: says that a payment never happened. Its
/// amount is due again, so a bill that was paid in full opens again. Undoing the
/// same payment again is a success.
///
/// If the till has made the receipt already, staff have to cancel that there.
///
/// A `conflict` names the reason in its field errors:
/// - `payment`: `online`, because money has moved, `refunded` if guests got
///   something back for this bill, or `counted` if it is in a cash report.
/// - `receipt`: `pending` while the till is making the receipt, or while nobody
///   knows whether it did.
/// - `table`: `taken` if the table has another open bill by now, or `gone`.
const undoPayment = Endpoint<UndoPaymentRequest, EmptyPayload>.post(
  '/api/v1/bills/undo-payment',
  decodeRequest: UndoPaymentRequest.fromJson,
  encodeRequest: _encodeUndo,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/bills/refund`: records what a guest got back for a paid bill.
/// The bill stays paid. If it has a receipt, staff have to correct that in the
/// till.
///
/// A refund that was recorded before is a success. A `conflict` names the reason
/// in its field errors: `bill` is `open` if it is not paid yet, `method` is
/// `other` if money cannot go back that way, `amount` is `left` if less than
/// this is left, and `key` is `taken` by something else. A `notFound` can mean
/// that somebody has undone the payment.
///
/// As for [recordPayment], an error without field errors says nothing about the
/// refund: send that again with the same key.
const refundPayment = Endpoint<RefundPaymentRequest, EmptyPayload>.post(
  '/api/v1/bills/refund',
  decodeRequest: RefundPaymentRequest.fromJson,
  encodeRequest: _encodeRefund,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/bills/paid`: the bills that are paid, some at a time.
const getPaidBills = Endpoint<PaidBillsRequest, PaidBillsDto>.post(
  '/api/v1/bills/paid',
  decodeRequest: PaidBillsRequest.fromJson,
  encodeRequest: _encodePaidRequest,
  decodeResponse: PaidBillsDto.fromJson,
  encodeResponse: _encodePaid,
);

/// Makes lines of an open bill cost less. Everyone who works here can.
///
/// If nothing is due then, the bill closes: at once if guests have paid for the
/// rest, else as soon as everything is served. One that cost nothing stays
/// closed, because it has no payment to undo.
///
/// It is refused as a [ApiErrorCode.conflict] with a field error: `items` if the
/// bill has changed since then, `bill` if it is closed, and `payments` if guests
/// have already paid more than it would come to.
const discountBill = Endpoint<DiscountBillRequest, EmptyPayload>.post(
  '/api/v1/bills/discount',
  decodeRequest: DiscountBillRequest.fromJson,
  encodeRequest: _encodeDiscount,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeDiscount(DiscountBillRequest value) =>
    value.toJson();

Map<String, Object?> _encodeRefund(RefundPaymentRequest value) =>
    value.toJson();

Map<String, Object?> _encodeUndo(UndoPaymentRequest value) => value.toJson();

Map<String, Object?> _encodePaidRequest(PaidBillsRequest value) =>
    value.toJson();

Map<String, Object?> _encodePaid(PaidBillsDto value) => value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeBills(OpenBillsDto value) => value.toJson();

Map<String, Object?> _encodePayment(RecordPaymentRequest value) =>
    value.toJson();

Map<String, Object?> _encodeMove(MoveToTableRequest value) => value.toJson();

Map<String, Object?> _encodeMoneyBack(FinishMoneyBackRequest value) =>
    value.toJson();
