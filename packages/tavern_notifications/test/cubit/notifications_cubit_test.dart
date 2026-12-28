import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_notifications/tavern_notifications.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');
final _signedOut = ApiError(code: .unauthorized, message: 'Sign in.');
const _sample = FakePushDevice.sample;

void main() {
  late FakeNotificationRepository server;
  late FakePushDevice device;
  late NotificationsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    server = FakeNotificationRepository();
    device = FakePushDevice();
    cubit = NotificationsCubit(server, device, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });

  test('is turned on and off by a tap', () async {
    await cubit.start();
    expect(cubit.state, const NotificationsOff());
    final states = expectLater(
      cubit.stream,
      emitsInOrder(const [
        NotificationsChanging(isTurningOn: true),
        NotificationsOn(),
        NotificationsChanging(isTurningOn: false),
        NotificationsOff(),
      ]),
    );
    await cubit.turnOn();
    expect(server.device, _sample);
    await cubit.turnOff();
    expect((server.device, device.subscription), (null, null));
    await states;
  });

  test('tells the server again after the next sign-in', () async {
    await cubit.start();
    await cubit.turnOn();
    cubit.stop();
    expect(cubit.state, const NotificationsLoading());
    expect(device.subscription, _sample);
    server.device = null; // The session has ended.
    await cubit.start();
    expect(cubit.state, const NotificationsOn());
    expect(server.device, _sample);
  });

  test('says why it cannot work', () async {
    for (final support in PushSupport.values.where((s) => s != .ready)) {
      device.support = support;
      await cubit.start();
      expect(cubit.state, NotificationsUnsupported(support));
      await cubit.turnOn();
      expect(server.device, isNull);
    }
    server.publicKey = null;
    await cubit.start();
    expect(cubit.state, const NotificationsNotOffered());
  });

  test('the person or the browser says no', () async {
    await cubit.start();
    device.isBroken = true;
    await cubit.turnOn();
    expect(cubit.state, const NotificationsOff(wasRefused: true));
    device.answer = .blocked;
    await cubit.turnOn();
    expect(cubit.state, const NotificationsUnsupported(.blocked));
    expect(server.device, isNull);
  });

  test('is off again if the server does not hear of it', () async {
    await cubit.start();
    server.errors.add(_offline);
    await cubit.turnOn();
    expect(cubit.state, NotificationsOff(error: _offline));
    expect(device.subscription, isNull);
  });

  test('is off for the browser also while the server is away', () async {
    await cubit.start();
    await cubit.turnOn();
    server.errors.add(_offline);
    await cubit.turnOff();
    expect(cubit.state, const NotificationsOff());
    expect(device.subscription, isNull);
  });

  test('can try again when the server was away at the start', () async {
    device.subscription = _sample;
    server.errors.add(_offline);
    await cubit.start();
    expect(cubit.state, NotificationsFailure(_offline));
    await cubit.start();
    expect(cubit.state, const NotificationsOn());
    expect(refusals, 0);
  });

  test('tries again by itself until the person signs out', () {
    fakeAsync((time) {
      device.subscription = _sample;
      server.errors.addAll([_offline, _offline]);
      unawaited(cubit.start());
      time.elapse(const Duration(seconds: 31));
      expect(cubit.state, NotificationsFailure(_offline));
      time.elapse(const Duration(seconds: 30));
      expect(cubit.state, const NotificationsOn());
      expect(server.device, _sample);

      server
        ..device = null
        ..errors.add(_offline);
      unawaited(cubit.start());
      time.flushMicrotasks();
      cubit.stop();
      time.elapse(const Duration(minutes: 5));
      expect(cubit.state, const NotificationsLoading());
      expect(server.device, isNull);
    });
  });

  test('reports that the session has ended', () async {
    server.errors.add(_signedOut);
    await cubit.start();
    expect(refusals, 1);
    await cubit.start();
    server.errors.add(_signedOut);
    await cubit.turnOn();
    expect(refusals, 2);
    await cubit.turnOn();
    server.errors.add(_signedOut);
    await cubit.turnOff();
    expect(refusals, 3);
  });

  test('a late no for the person before does not hurt the next', () async {
    await cubit.start();
    final late = Completer<void>();
    server
      ..delay = late.future
      ..errors.add(_signedOut);
    final turningOn = cubit.turnOn();
    await pumpEventQueue();
    cubit.stop();
    server.delay = null;
    await cubit.start();
    expect(cubit.state, const NotificationsOn());
    late.complete();
    await turningOn;
    expect(cubit.state, const NotificationsOn());
    expect((refusals, device.subscription), (0, _sample));
  });

  test('reports the end of the session also after closing', () async {
    final late = Completer<void>();
    server
      ..delay = late.future
      ..errors.add(_signedOut);
    final starting = cubit.start();
    await cubit.close();
    late.complete();
    await starting;
    expect(refusals, 1);
  });

  test('drops answers for the person before', () async {
    final answer = Completer<void>();
    server.delay = answer.future;
    final starting = cubit.start();
    cubit.stop();
    answer.complete();
    await starting;
    expect(cubit.state, const NotificationsLoading());

    server.delay = null;
    await cubit.start();
    final late = Completer<void>();
    server.delay = late.future;
    final turningOn = cubit.turnOn();
    await cubit.close();
    late.complete();
    await turningOn;
    cubit.stop();
    await cubit.start();
  });
}
