import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/src/ui/board_strings.dart';
import 'package:tavern_order_board/src/ui/order_card.dart';

import '../sample.dart';

void main() {
  testWidgets('offers the next step, unless it is on its way', (tester) async {
    final moves = <OrderStatus>[];
    Future<void> pump(OrderStatus status, {bool isMoving = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrderCard(
                order: sampleOrder(7, status: status),
                age: const Duration(minutes: 61),
                isMoving: isMoving,
                strings: .en,
                onMove: moves.add,
              ),
            ),
          ),
        );
    final next = find.byKey(const ValueKey('tavern_board_next_7'));
    for (final status in <OrderStatus>[.placed, .accepted, .ready]) {
      await pump(status);
      await tester.tap(next);
    }
    expect(moves, <OrderStatus>[.accepted, .ready, .served]);
    expect(find.text('Order 7, 1 h 1 min ago'), findsOneWidget);
    await pump(.placed, isMoving: true);
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
  });

  test('says how long ago an order came in', () {
    expect(BoardStrings.en.age(const Duration(seconds: -5)), 'Just now');
    expect(BoardStrings.sl.age(const Duration(minutes: 59)), 'pred 59 min');
  });
}
