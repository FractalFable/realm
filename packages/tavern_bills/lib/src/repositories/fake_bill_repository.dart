import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'bill_repository.dart';

/// Keeps bills in memory. For tests and previews.
class FakeBillRepository implements BillRepository {
  /// Creates a fake with [bills] at some of the [tables].
  FakeBillRepository({this.bills = const [], this.tables = const []});

  /// The open bills as they are now.
  List<BillDto> bills;

  /// Every table of the venue.
  List<BillTableDto> tables;

  /// What guests paid online although it was not due.
  List<MoneyBackDto> moneyBack = [];

  /// The paid bills, the newest first. Bills that are paid here join them.
  List<PaidBillDto> paidBills = [];

  /// How many paid bills one answer has.
  int paidPageSize = 30;

  /// Every refund that the app has sent, also those that failed.
  final List<RefundPaymentRequest> refunds = [];

  /// The refunds that count, by their key.
  final Map<PaymentKey, RefundPaymentRequest> _refunded = {};

  /// How many somebody has removed of a line that had so many before.
  final Map<(String orderId, int position, int seen), int> _removed = {};

  /// The payments that somebody has undone, by their id.
  final Set<int> _undone = {};

  /// The open bills from before they were paid, by their id.
  final Map<String, BillDto> _closed = {};

  /// The errors for the next calls, whatever they are. Nothing happens then.
  final List<ApiError> errors = [];

  /// The errors for the next fetches only.
  final List<ApiError> fetchErrors = [];

  /// How many of the next changes happen without their answer arriving.
  int lostAnswers = 0;

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the bills were fetched.
  int fetches = 0;

  /// Every payment that the app has sent, also those that failed.
  final List<RecordPaymentRequest> sent = [];

  /// The payments that count, by their key.
  final Map<PaymentKey, RecordPaymentRequest> recorded = {};

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Says that bills have changed, as the server does.
  void sayChanged([String type = billsChangedEvent]) => say(
    LiveReceived(
      LiveEvent(type: type, eventId: '1', occurredAt: DateTime.now()),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<void>> _change(ApiError? Function() run) async {
    final isLost = errors.isEmpty && lostAnswers > 0;
    final error = errors.isEmpty ? run() : errors.removeAt(0);
    if (isLost) {
      lostAnswers--;
    }
    await delay;
    return switch (error) {
      _ when isLost => Err(ApiError(code: .networkError, message: 'Lost.')),
      final error? => Err(error),
      null => const Ok(null),
    };
  }

  @override
  Future<ApiResult<OpenBillsDto>> fetch() async {
    fetches++;
    final queue = fetchErrors.isEmpty ? errors : fetchErrors;
    final error = queue.isEmpty ? null : queue.removeAt(0);
    final open = OpenBillsDto(
      bills: bills,
      tables: tables,
      moneyBack: moneyBack,
    );
    await delay;
    return error == null ? Ok(open) : Err(error);
  }

  @override
  Future<ApiResult<void>> pay(RecordPaymentRequest request) {
    sent.add(request);
    return _change(() {
      if (recorded.containsKey(request.key)) {
        return _undone.contains(_idOf(request.key))
            ? _refusedReversal('key', 'undone')
            : null;
      }
      final bill = _find((bill) => bill.id == request.billId);
      if (bill == null) {
        return ApiError(
          code: .notFound,
          message: 'No such bill.',
          fieldErrors: const {'bill': 'unknown'},
        );
      }
      if (request.amount.minorUnits > bill.due.minorUnits) {
        return ApiError(
          code: .conflict,
          message: 'Less is due.',
          fieldErrors: const {'amount': 'due'},
        );
      }
      recorded[request.key] = request;
      final paid = PaymentDto(
        method: request.method,
        amount: request.amount,
        id: _idOf(request.key),
        canUndo: true,
      );
      _put(bill, payments: [...bill.payments, paid]);
      return null;
    });
  }

  @override
  Future<ApiResult<void>> moveBill(String id, String tableId) => _change(() {
    final bill = _find((bill) => bill.id == id);
    final table = _table(tableId);
    if (bill == null || table == null) {
      return ApiError(code: .notFound, message: 'No such bill or table.');
    }
    final other = _find((bill) => bill.table.id == tableId);
    if (other == null || other == bill) {
      _put(bill, table: table);
    } else if (bill.payments.isNotEmpty && other.payments.isNotEmpty) {
      return _paymentsConflict;
    } else {
      // A payment never changes its bill, so the one that has some stays.
      final (keep, drop) = bill.payments.isEmpty
          ? (other, bill)
          : (bill, other);
      bills = [...bills]..remove(drop);
      _put(
        keep,
        table: table,
        orders: [...other.orders, ...bill.orders],
        payments: [...other.payments, ...bill.payments],
      );
    }
    return null;
  });

  @override
  Future<ApiResult<void>> moveOrder(String id, String tableId) => _change(() {
    final bill = _find((bill) => bill.orders.any((order) => order.id == id));
    final table = _table(tableId);
    if (bill == null || table == null) {
      return ApiError(code: .notFound, message: 'No such order or table.');
    }
    final order = bill.orders.firstWhere((order) => order.id == id);
    if (order.total.minorUnits > bill.due.minorUnits) {
      return _paymentsConflict;
    }
    _put(bill, orders: [...bill.orders]..remove(order));
    final other = _find((bill) => bill.table.id == tableId);
    if (other == null) {
      bills = [
        ...bills,
        BillDto(
          id: 'bill of ${order.id}',
          table: table,
          openedAt: order.placedAt,
          orders: [order],
          payments: const [],
          total: order.total,
          due: order.total,
        ),
      ];
    } else {
      _put(other, orders: [...other.orders, order]);
    }
    return null;
  });

  @override
  Future<ApiResult<void>> removeItem(RemoveOrderItemRequest request) =>
      _change(() {
        final RemoveOrderItemRequest(:orderId, :position, :quantity, :seen) =
            request;
        ApiError refused(String field, String reason) => ApiError(
          code: .conflict,
          message: 'That cannot be removed.',
          fieldErrors: {field: reason},
        );
        final key = (orderId, position, seen);
        if (_removed[key] case final before?) {
          return before == quantity ? null : refused('items', 'changed');
        }
        final bill = _find((bill) => bill.orders.any((o) => o.id == orderId));
        final order = bill?.orders.firstWhere((order) => order.id == orderId);
        final line = order?.lines
            .where((line) => line.position == position)
            .firstOrNull;
        if (bill == null || order == null || line?.quantity != seen) {
          return refused('items', 'changed');
        }
        final price = Money(
          minorUnits: line!.unitPrice.minorUnits * quantity,
          currencyCode: line.unitPrice.currencyCode,
        );
        if (price.minorUnits > bill.due.minorUnits) {
          return _paymentsConflict;
        }
        _removed[key] = quantity;
        final lines = [
          for (final other in order.lines)
            if (other != line)
              other
            else if (quantity < seen)
              line.withQuantity(seen - quantity),
        ];
        final changed = OrderDto(
          id: order.id,
          number: order.number,
          table: order.table,
          status: order.status,
          placedAt: order.placedAt,
          lines: lines,
          note: order.note,
          total: order.total - price,
          takenBy: order.takenBy,
          removed: [...order.removed, line.withQuantity(quantity)],
        );
        _put(
          bill,
          orders: [
            for (final other in bill.orders)
              // Without its last item, an order is cancelled.
              if (other != order) other else if (lines.isNotEmpty) changed,
          ],
        );
        return null;
      });

  @override
  Future<ApiResult<void>> discount(DiscountBillRequest request) => _change(() {
    final DiscountBillRequest(:billId, :percentOff, :seenTotal) = request;
    final bill = _find((bill) => bill.id == billId);
    if (bill == null) {
      return _refusedReversal('bill', 'closed');
    }
    OrderDto changed(OrderDto order) {
      final lines = [
        for (final line in order.lines)
          if (request.lines.contains((
            orderId: order.id,
            position: line.position,
          )))
            line.withPercentOff(percentOff)
          else
            line,
      ];
      return OrderDto(
        id: order.id,
        number: order.number,
        table: order.table,
        status: order.status,
        placedAt: order.placedAt,
        lines: lines,
        note: order.note,
        total: Money(
          minorUnits: lines.fold(
            0,
            (sum, line) => sum + line.unitPrice.minorUnits * line.quantity,
          ),
          currencyCode: order.total.currencyCode,
        ),
        takenBy: order.takenBy,
        removed: order.removed,
      );
    }

    final orders = [for (final order in bill.orders) changed(order)];
    if (listEquals(orders, bill.orders)) {
      return null;
    }
    if (bill.total != seenTotal) {
      return _refusedReversal('items', 'changed');
    }
    final paid = bill.total.minorUnits - bill.due.minorUnits;
    if (orders.fold(0, (sum, order) => sum + order.total.minorUnits) < paid) {
      return _paymentsConflict;
    }
    _put(bill, orders: orders);
    return null;
  });

  @override
  Future<ApiResult<void>> finishMoneyBack(String id) => _change(() {
    // Doing so twice is no mistake.
    moneyBack = [
      for (final other in moneyBack)
        if (other.id != id) other,
    ];
    return null;
  });

  @override
  Future<ApiResult<PaidBillsDto>> fetchPaid({String? after}) async {
    final queue = fetchErrors.isEmpty ? errors : fetchErrors;
    final error = queue.isEmpty ? null : queue.removeAt(0);
    final older = after == null
        ? paidBills
        : paidBills.skipWhile((bill) => bill.id != after).skip(1);
    final page = PaidBillsDto(
      bills: [...older.take(paidPageSize)],
      hasMore: older.length > paidPageSize,
    );
    await delay;
    return error == null ? Ok(page) : Err(error);
  }

  @override
  Future<ApiResult<void>> undoPayment(int id) => _change(() {
    if (_undone.contains(id)) {
      return null; // Doing so twice is no mistake.
    }
    bool isIt(PaymentDto payment) => payment.id == id;
    final open = _find((bill) => bill.payments.any(isIt));
    final paid = paidBills.where((bill) => bill.payments.any(isIt)).firstOrNull;
    final payments = open?.payments ?? paid?.payments;
    if (payments == null) {
      return _noPayment;
    }
    if (!payments.firstWhere(isIt).canUndo) {
      return _refusedReversal('payment', 'counted');
    }
    final others = [
      for (final payment in payments)
        if (!isIt(payment)) payment,
    ];
    if (open != null) {
      _undone.add(id);
      _put(open, payments: others);
      return null;
    }
    final before = _closed[paid!.id];
    if (before != null && _find((b) => b.table == before.table) != null) {
      return _refusedReversal('table', 'taken');
    }
    _undone.add(id);
    paidBills = [...paidBills]..remove(paid);
    if (before != null) {
      bills = [...bills, before];
      _put(before, payments: others);
    }
    return null;
  });

  @override
  Future<ApiResult<void>> refund(RefundPaymentRequest request) {
    refunds.add(request);
    return _change(() {
      if (_refunded[request.key] case final known?) {
        final isSame =
            jsonEncode(known.toJson()) == jsonEncode(request.toJson());
        return isSame ? null : _refusedReversal('key', 'taken');
      }
      final bill = paidBills
          .where((bill) => bill.payments.any((p) => p.id == request.paymentId))
          .firstOrNull;
      final payment = bill?.payments.firstWhere(
        (payment) => payment.id == request.paymentId,
      );
      if (bill == null || payment == null) {
        final isOpen = bills.any(
          (bill) => bill.payments.any((p) => p.id == request.paymentId),
        );
        return isOpen ? _refusedReversal('bill', 'open') : _noPayment;
      }
      if (!payment.method.refundMethods.contains(request.method)) {
        return _refusedReversal('method', 'other');
      }
      if (request.amount.currencyCode != payment.amount.currencyCode ||
          request.amount.minorUnits > payment.left.minorUnits) {
        return _refusedReversal('amount', 'left');
      }
      _refunded[request.key] = request;
      paidBills = [
        for (final other in paidBills)
          if (other != bill)
            other
          else
            PaidBillDto(
              id: bill.id,
              table: bill.table,
              closedAt: bill.closedAt,
              total: bill.total,
              payments: [
                for (final other in bill.payments)
                  PaymentDto(
                    method: other.method,
                    amount: other.amount,
                    id: other.id,
                    refunded: other == payment
                        ? other.amount - other.left + request.amount
                        : other.refunded,
                  ),
              ],
            ),
      ];
      return null;
    });
  }

  /// The id of the payment with this [key].
  int _idOf(PaymentKey key) => 1000 + recorded.keys.toList().indexOf(key);

  static final ApiError _noPayment = ApiError(
    code: .notFound,
    message: 'No such payment.',
    fieldErrors: const {'payment': 'unknown'},
  );

  static ApiError _refusedReversal(String field, String reason) => ApiError(
    code: .conflict,
    message: 'That cannot be done.',
    fieldErrors: {field: reason},
  );

  static final ApiError _paymentsConflict = ApiError(
    code: .conflict,
    message: 'There are part payments.',
    fieldErrors: const {'payments': 'paid'},
  );

  BillDto? _find(bool Function(BillDto bill) test) =>
      bills.where(test).firstOrNull;

  BillTableDto? _table(String id) =>
      tables.where((table) => table.id == id).firstOrNull;

  /// Changes a part of [bill], and closes it once nothing is due.
  void _put(
    BillDto bill, {
    BillTableDto? table,
    List<OrderDto>? orders,
    List<PaymentDto>? payments,
  }) {
    final nothing = Money(minorUnits: 0, currencyCode: bill.due.currencyCode);
    final newOrders = orders ?? bill.orders;
    final newPayments = payments ?? bill.payments;
    final total = newOrders.fold(nothing, (sum, order) => sum + order.total);
    final due = newPayments.fold(total, (sum, paid) => sum - paid.amount);
    final changed = BillDto(
      id: bill.id,
      table: table ?? bill.table,
      openedAt: bill.openedAt,
      orders: newOrders,
      payments: newPayments,
      total: total,
      due: due,
      isPayingOnline: bill.isPayingOnline,
    );
    bills = [
      for (final other in bills)
        if (other.id != bill.id) other else if (due.minorUnits > 0) changed,
    ];
    if (due.minorUnits == 0 && newPayments.isNotEmpty) {
      _closed[bill.id] = changed;
      paidBills = [
        PaidBillDto(
          id: bill.id,
          table: changed.table.table,
          closedAt: bill.openedAt.add(const Duration(hours: 1)),
          total: total,
          payments: newPayments,
        ),
        ...paidBills,
      ];
    }
  }

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
