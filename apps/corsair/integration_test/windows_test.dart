import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:corsair/main.dart' as app;
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Tests what only a Windows computer can: the program around the app.
///
///     flutter test integration_test -d windows
///
/// CI runs it. It starts a match in the real storage of the app, so elsewhere it
/// does nothing unless `CI` is set.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final skip = !Platform.isWindows || !Platform.environment.containsKey('CI');

  testWidgets('reads every sound', (tester) async {
    for (final sound in TableSound.values) {
      final file = await rootBundle.load(sound.asset);
      final milliseconds = await const MethodChannel('corsair/sounds')
          .invokeMethod<int>('load', {
            'name': sound.name,
            'file': Uint8List.sublistView(file),
          });
      expect(milliseconds, greaterThan(20), reason: sound.name);
    }
  }, skip: skip);

  testWidgets('plays a match and keeps it on the computer', (tester) async {
    await app.main();
    final play = find.byKey(const ValueKey('corsair_quick_solo_button'));
    await _waitFor(tester, play);
    // The page is still coming in.
    await tester.pump(const Duration(seconds: 2));
    await _takePicture(tester, 'windows-lobby');
    await tester.tap(play);
    await _waitFor(tester, find.byType(GameTableScreen));
    await tester.pump(const Duration(seconds: 5));
    await _takePicture(tester, 'windows-match');

    final kept = LocalMatchStore(openAppStorage('corsair')).load(.soloBot);
    expect(kept, isNotNull);
  }, skip: skip);

  testWidgets('is still signed in at the next start', (tester) async {
    // Where the app looks for a server if nobody names one.
    final server = await HttpServer.bind('localhost', 8080);
    addTearDown(() => server.close(force: true));
    var signIns = 0;
    final sockets = <String?>[];
    server.listen((request) async {
      final HttpRequest(:uri, :headers, :response) = request;
      final isSignedIn = headers.value('cookie') == 'session=ana';
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        sockets.add(headers.value('cookie'));
        response.statusCode = 503;
      } else if (headers.value('origin') != 'http://localhost:8080') {
        response.statusCode = 403;
      } else if (uri.path == signIn.path) {
        signIns++;
        response.headers.set('set-cookie', 'session=ana; Max-Age=600; Secure');
        response.write(jsonEncode(_session.toJson()));
      } else if (uri.path == resumeSession.path) {
        final session = ResumedSessionDto(isSignedIn ? _session : null);
        response.write(jsonEncode(session.toJson()));
      } else if (uri.path == getMyProfile.path && isSignedIn) {
        response.write(jsonEncode(_profile.toJson()));
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });

    final storage = openAppStorage('corsair');
    addTearDown(() => storage.remove('session'));
    final config = ClientEndpointConfig(
      apiBaseUrl: Uri.parse('http://localhost:8080'),
    );
    final api = ApiClient(
      config: config,
      httpClient: openServerSession(config, storage).openHttp(),
    );
    final answer = await api.call(
      signIn,
      const SignInRequest(email: 'ana@example.com', password: 'calm harbors'),
    );
    api.close();
    expect(answer.errorOrNull, isNull);
    expect(storage.read('session'), isNot(contains('ana')));

    await app.main();
    // Only somebody who is signed in listens for news.
    for (var i = 0; i < 300 && sockets.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(sockets.firstOrNull, 'session=ana');
    expect(signIns, 1);
    await _takePicture(tester, 'windows-signed-in');
  }, skip: skip);
}

const _session = SessionDto(
  accountId: 'ana',
  email: 'ana@example.com',
  role: .member,
  idleMinutes: 30,
);

const _profile = PlayerProfileDto(
  accountId: 'ana',
  handle: 'Ana',
  avatarSeed: 1,
  mmrCasual: 1000,
  mmrRanked: 1000,
  wins: 0,
  losses: 0,
);

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
}

Future<void> _takePicture(WidgetTester tester, String name) async {
  final folder = Platform.environment['SCREENSHOTS'];
  if (folder == null) {
    return;
  }
  final view = tester.binding.renderViews.first;
  final picture = await (view.debugLayer! as OffsetLayer).toImage(
    view.paintBounds,
  );
  final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  File('$folder/$name.png').writeAsBytesSync(Uint8List.sublistView(bytes!));
}
