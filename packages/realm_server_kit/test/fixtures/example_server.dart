import 'dart:io';

import 'package:realm_server_kit/realm_server_kit.dart';

/// Started by `server_program_test.dart`, because it needs a whole program.
Future<void> main() => runServerProgram(() async {
  final settings = ServerSettings(Platform.environment);
  await serveUntilStopped(
    createRealmApp(
      RealmServerSpec(serviceName: 'example', bootstrapPayload: () => {}),
    ),
    name: 'example_server',
    address: await lookUpHost(settings.host),
    port: settings.readPort(),
    hints: ['A hint.'],
  );
  stdout.writeln('Stopped.');
});
