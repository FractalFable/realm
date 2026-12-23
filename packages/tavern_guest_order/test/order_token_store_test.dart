import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

void main() {
  test('keeps the newest tokens, each once', () {
    final tokens = [
      for (var i = 0; i < MyOrdersRequest.maxTokens + 2; i++)
        OrderToken.random(),
    ];
    final store = OrderTokenStore.inMemory();
    tokens.forEach(store.add);
    expect(store.load(), tokens.sublist(2));
    store
      ..add(tokens.last)
      ..remove(tokens[2]);
    expect(store.load(), tokens.sublist(3));
  });

  test('starts anew if what it finds is broken', () {
    for (final text in ['', '{}', '[1]', '["short"]', 'null']) {
      final store = OrderTokenStore(read: () => text, write: (_) {});
      expect(store.load(), isEmpty, reason: text);
    }
  });
}
