import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

void main() {
  test('a device that is no browser gets no notifications', () async {
    const device = BrowserPushDevice(worker: 'push_worker.js');
    expect(device.support, PushSupport.none);
    expect(await device.resume('key'), isNull);
    expect(await device.subscribe('key'), isNull);
    await device.unsubscribe();
  });
}
