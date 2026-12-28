import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/src/ui/order_notices_strings.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

import '../sample.dart';

const _switch = ValueKey('tavern_order_notices_switch');
const _note = ValueKey('tavern_order_notices_note');

void main() {
  late FakeGuestOrderRepository server;
  late FakePushDevice device;
  setUp(() {
    server = FakeGuestOrderRepository()..noticeKey = 'server-key';
    device = FakePushDevice();
  });

  /// Opens the guest's orders, with one to take away.
  Future<void> pump(
    WidgetTester tester, {
    GuestLanguage language = .en,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final tokens = OrderTokenStore.inMemory()..add(.random());
    await server.place(
      PlaceOrderRequest(
        pickupName: 'Eva',
        token: tokens.load().single,
        items: [OrderItemRequest(itemId: 'Lager', quantity: 1)],
        note: null,
        expectedTotal: lager.price,
      ),
    );
    final orders = MyOrdersCubit(server, tokens);
    final notices = OrderNoticesCubit(
      server,
      tokens,
      device,
      language: () => language,
      onTold: () {},
    );
    addTearDown(orders.close);
    addTearDown(notices.close);
    await tester.pumpWidget(
      MultiBlocProvider(
        key: UniqueKey(),
        providers: [
          BlocProvider.value(value: orders),
          BlocProvider.value(value: notices),
        ],
        child: BlocListener<MyOrdersCubit, List<OrderDto>>(
          listener: (_, orders) => unawaited(notices.follow(orders)),
          child: RealmApp(
            title: 'Example Realm',
            branding: VenueBranding(
              name: 'Example Venue',
              primaryColorArgb: seed,
            ),
            brightness: brightness,
            home: MyOrdersPage(languageCode: language.name),
          ),
        ),
      ),
    );
    await orders.refresh();
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) =>
      tester.widget<RealmSwitchTile>(find.byKey(_switch)).value;
  Future<void> tap(WidgetTester tester) async {
    await tester.tap(find.byKey(_switch));
    await tester.pumpAndSettle();
  }

  testWidgets('the switch turns it on and off', (tester) async {
    await pump(tester);
    expect(isOn(tester), isFalse);
    await tap(tester);
    expect(isOn(tester), isTrue);
    expect(find.textContaining('You can close this page'), findsOneWidget);
    await tap(tester);
    expect((isOn(tester), server.notices), (false, null));
  });

  testWidgets('never says to close the page too early', (tester) async {
    await pump(tester);
    server.noticeErrors.add(offline);
    await tap(tester);
    expect(find.textContaining('leave this page open'), findsOneWidget);
    expect(find.textContaining('You can close this page'), findsNothing);
  });

  testWidgets('says what to do if it does not work', (tester) async {
    device.isBroken = true;
    await pump(tester);
    await tap(tester);
    expect(find.textContaining('Choose Allow'), findsOneWidget);
    device.support = .needsInstall;
    await pump(tester);
    expect(find.byKey(_switch), findsNothing);
    expect(find.byKey(_note), findsOneWidget);
    expect(find.textContaining('keep this page open'), findsOneWidget);
  });

  testWidgets('goes away once the order is ready', (tester) async {
    await pump(tester);
    server.orders.updateAll((_, order) => order.withStatus(.ready));
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.byKey(_switch), findsNothing);
    expect(find.textContaining('Ready to collect'), findsOneWidget);
  });

  testWidgets('every language has its own texts', (tester) async {
    final all = [
      for (final language in GuestLanguage.values)
        OrderNoticesStrings.fromCode(language.name),
    ];
    expect(all.toSet(), hasLength(GuestLanguage.values.length));
  });

  for (final (size, textScale) in const [
    (Size(320, 568), 1.0),
    (Size(568, 320), 2.0),
  ]) {
    testWidgets('fits on a phone of $size', (tester) async {
      device.support = .blocked;
      for (final support in <PushSupport>[.blocked, .ready]) {
        device.support = support;
        await pump(tester, language: .de, size: size, textScale: textScale);
        expect(tester.takeException(), isNull);
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      }
    });
  }

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets('meets the guidelines in ${brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, brightness: brightness, seed: seed, size: size);
      for (var taps = 0; taps < 2; taps++) {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tap(tester);
      }
      semantics.dispose();
    });
  }
}
