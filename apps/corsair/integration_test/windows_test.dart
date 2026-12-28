import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:ffi' as ffi show Size;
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

  testWidgets('takes a picture from the window for files', (tester) async {
    final folder = Directory.systemTemp.createTempSync('corsair');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}\\my sea.png')..writeAsBytesSync([1, 2]);

    Future<PictureFile?> pick({required String? type}) async {
      final picked = const DevicePictureFiles().pick();
      var window = 0;
      for (var i = 0; i < 150 && window == 0; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        window = _findWindow(0, 0, _text('#32770'), _text('Choose a picture'));
      }
      expect(window, isNot(0));
      await tester.pump(const Duration(seconds: 2));
      if (type != null) {
        // The field for the name.
        var field = window;
        for (final name in ['ComboBoxEx32', 'ComboBox', 'Edit']) {
          field = _findWindow(field, 0, _text(name), nullptr);
          expect(field, isNot(0), reason: 'The window has no $name.');
        }
        _sendMessage(field, _wmSetText, 0, _text(type).address);
      }
      _postMessage(window, _wmCommand, type == null ? _idCancel : _idOk, 0);
      return await picked.timeout(const Duration(seconds: 20));
    }

    final picture = await pick(type: file.path);
    expect(picture?.name, 'my sea.png');
    expect(picture?.bytes, [1, 2]);
    expect(await pick(type: null), isNull);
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

  testWidgets('fills the screen and goes back', (tester) async {
    await app.main();
    final settings = find.byKey(const ValueKey('corsair_settings_button'));
    await _waitFor(tester, settings);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(settings);
    final fullscreen = find.byKey(
      const ValueKey('corsair_settings_fullscreen'),
    );
    await _waitFor(tester, fullscreen);
    await tester.pump(const Duration(seconds: 1));
    await _takePicture(tester, 'windows-settings');

    final screen = tester.view.display.size;
    final window = tester.view.physicalSize;
    expect(window, isNot(screen));
    for (final size in [screen, window]) {
      await tester.tap(fullscreen);
      for (var i = 0; i < 50 && tester.view.physicalSize != size; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.view.physicalSize, size);
    }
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

const _wmSetText = 0x000C;
const _wmCommand = 0x0111;
const _idOk = 1;
const _idCancel = 2;

final _user32 = DynamicLibrary.open('user32.dll');
final _findWindow = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, IntPtr, Pointer<Uint16>, Pointer<Uint16>),
      int Function(int, int, Pointer<Uint16>, Pointer<Uint16>)
    >('FindWindowExW');
final _sendMessage = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr),
      int Function(int, int, int, int)
    >('SendMessageW');
final _postMessage = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
      int Function(int, int, int, int)
    >('PostMessageW');
final _allocate = DynamicLibrary.open('ole32.dll')
    .lookupFunction<
      Pointer<Uint16> Function(ffi.Size),
      Pointer<Uint16> Function(int)
    >('CoTaskMemAlloc');

/// [text] for Windows. It stays until the test ends.
Pointer<Uint16> _text(String text) {
  final units = [...text.codeUnits, 0];
  final place = _allocate(units.length * 2);
  place.asTypedList(units.length).setAll(0, units);
  return place;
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
