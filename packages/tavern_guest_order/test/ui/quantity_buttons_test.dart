import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey('tavern_order_$name'));

  testWidgets('counts one item up to the limit, in Slovenian', (tester) async {
    final cubit = CartCubit(
      FakeGuestOrderRepository(),
      .inMemory(),
      onPlaced: (_) {},
      onMenuChanged: () {},
    );
    final table = TableCubit(
      FakeGuestOrderRepository()..errors.add(offline),
      code: code.value,
    );
    addTearDown(cubit.close);
    addTearDown(table.close);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: RealmPage(
          child: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider.value(value: table),
            ],
            child: QuantityButtons(item: CartItem(lager), languageCode: 'sl'),
          ),
        ),
      ),
    );
    await table.load();
    await tester.pump();
    expect(find.text('Dodaj'), findsNothing); // The table is not known.
    cubit.setQuantity(CartItem(lager), 1);
    await tester.pumpAndSettle();
    expect(tester.widget<RealmIconButton>(key('more_Lager')).onPressed, isNull);
    await tester.tap(key('less_Lager'));
    expect(cubit.state.cart.isEmpty, isTrue);
    await table.load();
    await tester.pump();
    expect(find.text('Dodaj'), findsOneWidget);
    await tester.tap(key('add_Lager'));
    await tester.pump();
    expect(find.byTooltip('En več: Pivo'), findsOneWidget);
    await tester.tap(key('more_Lager'));
    expect(cubit.state.cart.count, 2);

    cubit.setQuantity(CartItem(lager), maxOrderQuantity);
    await tester.pump();
    expect(tester.widget<RealmIconButton>(key('more_Lager')).onPressed, isNull);
    cubit.setQuantity(CartItem(lager), 1);
    await tester.pump();
    await tester.tap(key('less_Lager'));
    await tester.pump();
    expect(cubit.state.cart.isEmpty, isTrue);
    expect(key('add_Lager'), findsOneWidget);
  });

  testWidgets('says at which table the guest sits, or why not', (tester) async {
    final repository = FakeGuestOrderRepository();
    Future<void> pump() async {
      final cubit = TableCubit(repository, code: code.value);
      addTearDown(cubit.close);
      unawaited(cubit.load());
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          home: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: const TableNotice(languageCode: 'en'),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    repository.errors.add(offline);
    await pump();
    expect(find.textContaining('could not reach the server'), findsOneWidget);
    await tester.tap(key('table_retry_button'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Table 12, Terrace'), findsOneWidget);

    repository.errors.add(ApiError(code: .notFound, message: 'Old.'));
    await pump();
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(key('table_retry_button'), findsNothing);
  });
}
