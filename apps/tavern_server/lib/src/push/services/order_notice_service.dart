import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'package:realm_auth/realm_auth.dart' show hashSecretToken;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/order_notice_repository.dart';
import 'push_service.dart';

/// Tells guests on their phone that their takeaway order is ready, or that it
/// was cancelled, also while the page is closed.
///
/// As for staff, a notification never has a name, a price, or what was ordered.
class OrderNoticeService(
  final OrderNoticeRepository _notices,
  final PushService _push,
) {
  /// How long a push service keeps a notification for a phone that is offline.
  /// Longer than for staff, because the order waits for the guest.
  static const life = Duration(hours: 1);

  /// What is on its way now, by the number of the order.
  final Map<int, Future<void>> _sending = {};

  /// The key that a guest's browser needs.
  Future<PushKeyDto> key() => _push.key();

  /// Tells the guest's browser about these orders from now on.
  Future<ApiResult<void>> start(OrderNoticesRequest request) async {
    if (!PushService.accepts(request.browser)) {
      return Err(invalidBrowser);
    }
    await _notices.save(
      _hashes(request.tokens),
      browser: request.browser,
      language: request.language,
    );
    return const Ok(null);
  }

  /// Says nothing more about these orders.
  Future<void> stop(MyOrdersRequest request) =>
      _notices.delete(_hashes(request.tokens));

  /// Sends what guests have not heard yet. Call it after every change of an
  /// order is stored, and do not wait for it: this can take a while, and never
  /// fails.
  Future<void> sendNews() async {
    try {
      // First, because news that is taken does not come back.
      if ((await _push.key()).publicKey == null) {
        return;
      }
      final news = await _notices.take(life: life);
      await [for (final one in news) _sendInTurn(one)].wait;
    } on Object catch (e) {
      // The guest's page shows it too.
      stderr.writeln('Could not notify guests: ${e.runtimeType}');
    }
  }

  /// Sends [news] once what came before it about the same order is out, or
  /// "ready" could arrive after "cancelled".
  Future<void> _sendInTurn(OrderNews news) async {
    final before = _sending[news.number];
    final sending = _sending[news.number] = Future(() async {
      await before;
      await _push.deliver(
        jsonEncode({
          'order': news.number,
          'status': news.status.name,
          'language': news.language,
        }),
        to: [news.browser],
        life: life,
        forget: _notices.forget,
        isCurrent: () => _notices.isCurrent(news),
      );
    });
    await sending;
    if (identical(_sending[news.number], sending)) {
      _sending.remove(news.number)?.ignore();
    }
  }

  static List<List<int>> _hashes(List<OrderToken> tokens) => [
    for (final token in tokens) hashSecretToken(token.value),
  ];
}
