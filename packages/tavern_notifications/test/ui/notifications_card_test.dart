import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_notifications/src/ui/notifications_strings.dart';
import 'package:tavern_notifications/tavern_notifications.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_notifications_$name'));

void main() {
  late FakeNotificationRepository server;
  late FakePushDevice device;
  setUp(() {
    server = FakeNotificationRepository();
    device = FakePushDevice();
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = NotificationsCubit(server, device, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.start());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: ListView(children: const [NotificationsCard()]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) =>
      tester.widget<RealmSwitchTile>(_key('switch')).value;

  testWidgets('the switch turns them on and off', (tester) async {
    await pump(tester);
    expect((isOn(tester), server.device), (false, null));
    expect(_key('note'), findsNothing);
    await tap(tester, 'switch');
    expect((isOn(tester), server.device), (true, FakePushDevice.sample));
    await tap(tester, 'switch');
    expect((isOn(tester), server.device), (false, null));
  });

  testWidgets('says what went wrong', (tester) async {
    device.isBroken = true;
    await pump(tester);
    await tap(tester, 'switch');
    expect(isOn(tester), isFalse);
    expect(find.textContaining('Choose Allow'), findsOneWidget);
    device.isBroken = false;
    await tap(tester, 'switch');
    expect(isOn(tester), isTrue);
    expect(_key('note'), findsNothing);
  });

  testWidgets('does not blame the browser for the server', (tester) async {
    await pump(tester);
    server.errors.add(ApiError(code: .networkError, message: 'Offline.'));
    await tap(tester, 'switch');
    expect(isOn(tester), isFalse);
    expect(find.textContaining('could not reach'), findsOneWidget);
  });

  testWidgets('can try again', (tester) async {
    server.errors.add(ApiError(code: .networkError, message: 'Offline.'));
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(_key('retry_button'), findsNothing);
    expect(tester.widget<RealmSwitchTile>(_key('switch')).onChanged, isNotNull);
  });

  testWidgets('explains what to do on an iPhone, in Slovenian', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    device.support = .needsInstall;
    await pump(tester);
    expect(find.textContaining('Dodaj na začetni zaslon'), findsOneWidget);
    expect(tester.widget<RealmSwitchTile>(_key('switch')).onChanged, isNull);
  });

  test('has a reason for each device that cannot', () {
    for (final strings in NotificationsStrings.values) {
      final reasons = {
        for (final support in PushSupport.values)
          if (support != .ready) strings.unsupported(support),
      };
      expect(reasons, hasLength(PushSupport.values.length - 1));
    }
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets('meets the guidelines in ${brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      server.errors.add(ApiError(code: .networkError, message: 'Offline.'));
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
