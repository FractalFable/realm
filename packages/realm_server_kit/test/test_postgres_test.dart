import 'dart:io';

import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

void main() {
  test('takes another port when somebody else was faster', () async {
    final other = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(other.close);
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final ports = [other.port, free.port];
    await free.close();
    final postgres = await TestPostgres.start(
      nextPort: () async => ports.removeAt(0),
    );
    addTearDown(postgres.stop);
    expect(ports, isEmpty);
    expect(await postgres.createDatabase(), 'test_1');
  });
}
