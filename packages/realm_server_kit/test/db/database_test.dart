import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a malformed URL is refused without repeating the password', () {
    for (final url in [
      'postgres://user:hunter2@host:port/db',
      'mysql://user:hunter2@host/db',
      'postgres://user:hunter2@host/db?unknown=1',
      'hunter2',
    ]) {
      expect(
        () => openDatabase(url),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            isNot(contains('hunter2')),
          ),
        ),
        reason: url,
      );
    }
  });

  test('runs queries side by side on up to the allowed connections', () async {
    final postgres = await TestPostgres.start();
    addTearDown(postgres.stop);
    Future<int> connections(String url) async {
      final pool = openDatabase(url);
      final ids = await Future.wait([
        for (var i = 0; i < 3; i++)
          pool.execute('SELECT pg_backend_pid(), pg_sleep(0.2)'),
      ]);
      await pool.close();
      return {for (final result in ids) result.single.first}.length;
    }

    final url = postgres.url('postgres');
    expect(await connections(url), 3);
    expect(await connections('$url&max_connection_count=1'), 1);
  });
}
