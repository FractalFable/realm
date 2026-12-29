import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart' show PgException;
import 'package:relic/relic.dart';

/// Runs a [command] of a server's program. If the operator can do something
/// about a failure, it prints what is wrong and ends the program with code 1.
Future<void> runServerProgram(Future<void> Function() command) async {
  try {
    await command();
  } on FormatException catch (e) {
    failServerProgram(e.message);
    // Realm's startup checks report a bad setup this way.
    // ignore: avoid_catching_errors
  } on StateError catch (e) {
    failServerProgram(e.message);
  } on PgException catch (e) {
    failServerProgram('Database error: ${e.message}');
  } on TimeoutException {
    failServerProgram('The database did not answer in time.');
  } on IOException catch (e) {
    // Names the address or port, never the database URL. TLS errors have line
    // breaks in them.
    failServerProgram('$e'.replaceAll(RegExp(r'\s+'), ' '));
  }
}

/// Prints [message] as an error. The program then ends with code 1, once
/// everything else is done.
void failServerProgram(String message) {
  stderr.writeln(message);
  exitCode = 1;
}

/// The address of [host], for [serveUntilStopped].
///
/// Look it up before the database is migrated, because it can be wrong.
Future<InternetAddress> lookUpHost(String host) async =>
    (await InternetAddress.lookup(host)).firstOrNull ??
    InternetAddress.loopbackIPv4;

/// Serves [app] until the operator or the container stops the program.
///
/// Prints where the server [name] listens, then the [hints] for the operator.
/// While it runs, it calls [everyMinute], which has to handle its own errors.
Future<void> serveUntilStopped(
  RelicApp app, {
  required String name,
  required InternetAddress address,
  required int port,
  List<String> hints = const [],
  Future<void> Function()? everyMinute,
}) async {
  final server = await app.serve(
    address: address,
    port: port,
    // By default only 128 can connect at once, and a phone that finds no room
    // waits for a second.
    backlog: 1024,
  );
  stdout.writeln('$name listening on ${address.address}:${server.port}');
  hints.forEach(stdout.writeln);

  final stopped = Completer<void>();
  final signals = [
    for (final signal in [
      ProcessSignal.sigint,
      if (!Platform.isWindows) ProcessSignal.sigterm,
    ])
      signal.watch().listen((_) {
        if (!stopped.isCompleted) {
          stopped.complete();
        }
      }),
  ];
  final timer = everyMinute == null
      ? null
      : Timer.periodic(
          const Duration(minutes: 1),
          (_) => unawaited(everyMinute()),
        );
  await stopped.future;
  timer?.cancel();
  for (final signal in signals) {
    await signal.cancel();
  }
  await app.close();
}
