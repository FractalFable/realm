import 'package:realm_llm/realm_llm.dart';
import 'package:tavern_core/tavern_core.dart';

import '../fiscal/pos_fiscal_provider.dart';
import '../fiscal/sales/till_reports.dart';
import '../messages/message_sender.dart';
import '../payments/payment_provider.dart';
import '../weather/weather_provider.dart';

/// What is wrong with a service, and what it or the server said about that.
typedef ServiceTrouble = ({ServiceProblem problem, String? detail});

/// Remembers how the last calls to an outside service with one key went. A new
/// key gets a new watch, because calls with the old one can still go out.
class ServiceWatch({final DateTime Function() _clock = DateTime.now}) {
  DateTime? _latestAt;
  DateTime? _workedAt;
  DateTime? _failedAt;
  ServiceTrouble? _trouble;

  /// When a call last worked.
  DateTime? get workedAt => _workedAt;

  /// When a call last failed.
  DateTime? get failedAt => _failedAt;

  /// What was wrong with the last call, or `null` if it worked.
  ServiceTrouble? get trouble => _trouble;

  /// Notes a call that went out at [askedAt], or just now, and what was wrong
  /// with it. Does nothing if a later call is known already.
  void note(ServiceTrouble? trouble, {DateTime? askedAt}) {
    final time = askedAt ?? _clock();
    if (_latestAt?.isAfter(time) ?? false) {
      return;
    }
    _latestAt = time;
    _trouble = trouble;
    if (trouble == null) {
      _workedAt = time;
    } else {
      _failedAt = time;
    }
  }

  /// Makes the call [ask], and passes on whatever comes out of it. [explain]
  /// says what an exception of type [E] means, or `null` if it says nothing
  /// about the service. Other exceptions never do.
  Future<T> follow<T, E extends Exception>(
    Future<T> Function() ask,
    ServiceTrouble? Function(E exception) explain,
  ) async {
    final askedAt = _clock();
    try {
      final answer = await ask();
      note(null, askedAt: askedAt);
      return answer;
    } on E catch (e) {
      if (explain(e) case final trouble?) {
        note(trouble, askedAt: askedAt);
      }
      rethrow;
    }
  }
}

/// A language model whose calls are followed.
class WatchedLlm(final LlmProvider _llm, final ServiceWatch _watch)
    implements LlmProvider {
  static ServiceTrouble? _explain(LlmException e) => switch (e.problem) {
    .declined || .cancelled => null,
    .key => (problem: .key, detail: e.reason),
    .limit => (problem: .limit, detail: e.reason),
    .unreachable || .unavailable => (problem: .unavailable, detail: e.reason),
    .request => (problem: .failed, detail: e.reason),
  };

  @override
  Future<LlmTurn> next(LlmRequest request) =>
      _watch.follow(() => _llm.next(request), _explain);
}

/// A payment service whose calls are followed.
class WatchedPayments(
  final PaymentProvider _payments,
  final ServiceWatch _watch,
) implements PaymentProvider {
  static ServiceTrouble? _explain(PaymentProviderException e) =>
      switch (e.problem) {
        null => null,
        final problem => (problem: problem, detail: e.reason),
      };

  @override
  Future<PaymentPage> open(PaymentOrder order) =>
      _watch.follow(() => _payments.open(order), _explain);

  @override
  Future<ProviderPayment> check(String transactionId) =>
      _watch.follow(() => _payments.check(transactionId), _explain);
}

/// A service that delivers messages, whose calls are followed.
class WatchedMessages(final MessageSender _sender, final ServiceWatch _watch)
    implements MessageSender {
  static ServiceTrouble? _explain(MessageException e) => switch (e.problem) {
    null => null,
    final problem => (problem: problem, detail: e.reason),
  };

  @override
  Future<void> send(OutgoingMessage message) =>
      _watch.follow(() => _sender.send(message), _explain);
}

/// A till whose calls are followed.
class WatchedTill(final PosFiscalProvider _till, final ServiceWatch _watch)
    implements PosFiscalProvider {
  @override
  Future<List<TillEntry>> articles() =>
      _watch.follow(_till.articles, _explainReading);

  @override
  Future<List<TillEntry>> paymentMethods() =>
      _watch.follow(_till.paymentMethods, _explainReading);

  @override
  Future<String> createSale(FiscalSale sale) =>
      _watch.follow(() => _till.createSale(sale), _explainTill);

  @override
  Future<FiscalCodes?> codesOf(String tillId) =>
      _watch.follow(() => _till.codesOf(tillId), _explainTill);

  @override
  Future<void> confirm(String tillId) =>
      _watch.follow(() => _till.confirm(tillId), _explainTill);
}

/// The reports of a till whose calls are followed.
class WatchedTillReports(final TillReports _till, final ServiceWatch _watch)
    implements TillReports {
  @override
  String get tillId => _till.tillId;

  @override
  Future<TillDay> salesOn(DateTime day) =>
      _watch.follow(() => _till.salesOn(day), _explainReading);
}

/// Without the detail, which is in the till's own words and could quote anything.
ServiceTrouble? _explainTill(FiscalException e) => switch (e) {
  FiscalAccessDenied() => (problem: .key, detail: null),
  FiscalUnavailable() => (problem: .unavailable, detail: null),
  FiscalUnclear() => (problem: .failed, detail: null),
  // About one sale, and staff see it at the receipt. The till may not even have
  // been asked.
  FiscalRefused() => null,
};

/// Nothing in a question about all of the till is about one sale, so a refusal
/// means that something is wrong with the account.
ServiceTrouble? _explainReading(FiscalException e) =>
    e is FiscalRefused ? (problem: .failed, detail: null) : _explainTill(e);

/// A weather service whose calls are followed.
class WatchedWeather(final WeatherProvider _weather, final ServiceWatch _watch)
    implements WeatherProvider {
  static ServiceTrouble _explain(WeatherException e) =>
      (problem: .unavailable, detail: e.reason);

  @override
  Future<WeatherReport> fetch({WeatherReport? last}) =>
      _watch.follow(() => _weather.fetch(last: last), _explain);
}
