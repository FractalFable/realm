import 'dart:convert';
import 'dart:ffi' as ffi show Size;
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:corsair/main.dart' as app;
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

/// Tests what only a Windows computer or a Mac can: the program around the app.
///
///     flutter test integration_test -d windows
///     flutter test integration_test -d macos
///
/// CI runs it. It starts a match in the real storage of the app, so elsewhere it
/// does nothing unless `CI` is set.
void main() {
  // None of the tests takes half as long. Without a limit, one that hangs stops
  // the job only after half an hour.
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().defaultTestTimeout =
      const Timeout(Duration(minutes: 1));
  final skip =
      !(Platform.isWindows || Platform.isMacOS) ||
      !Platform.environment.containsKey('CI');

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

  testWidgets('plays a song to its end', (tester) async {
    final folder = Directory.systemTemp.createTempSync('corsair');
    addTearDown(() => folder.deleteSync(recursive: true));
    const channel = MethodChannel('corsair/music');
    Future<String?> play(String name, List<int> bytes) async {
      final song = File('${folder.path}${Platform.pathSeparator}$name')
        ..writeAsBytesSync(bytes);
      await channel.invokeMethod<void>('play', {
        'file': song.path,
        'volume': 0.5,
      });
      String? state = 'playing';
      for (var i = 0; i < 100 && state == 'playing'; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        state = await channel.invokeMethod<String>('state');
      }
      return state;
    }

    // What Windows says on a computer without speakers, such as that of CI
    // (MF_E_NO_AUDIO_PLAYBACK_DEVICE). It has read the song by then, because one
    // that it cannot read fails in another way.
    const noSpeakers = 'failed -1072875782';
    expect(
      await play('broken.wav', List.filled(5000, 7)),
      allOf(startsWith('failed'), isNot(noSpeakers)),
    );
    // One second of silence, with a name that is no address.
    expect(
      await play('My #1 song 100%.wav', _silence(seconds: 1)),
      anyOf('ended', noSpeakers),
    );
    await channel.invokeMethod<void>('stop');
    expect(await channel.invokeMethod<String>('state'), 'stopped');
  }, skip: skip);

  testWidgets('takes a picture from the window for files', (tester) async {
    final folder = Directory.systemTemp.createTempSync('corsair');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}\\my sea.png')..writeAsBytesSync([1, 2]);

    Future<PictureFile?> pick({required String? type}) async {
      final picked = const DevicePictureFiles().pick();
      // Windows gives Flutter everything that waits at once. The next frame has
      // to come even if it waits together with the window. This runs on the
      // thread that opens the window, so both wait until the sleep is over.
      final frame = tester.pump();
      sleep(const Duration(milliseconds: 50));
      await frame;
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
    // The panel of a Mac belongs to another program.
  }, skip: skip || Platform.isMacOS);

  testWidgets('takes a copied picture', (tester) async {
    Future<Uint8List?> pasteAfter(String command) async {
      final copied = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        'Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $command',
      ]);
      expect(copied.exitCode, 0, reason: '${copied.stderr}');
      return await const MethodChannel('corsair/pictures')
          .invokeMethod<Uint8List>('paste');
    }

    final file = await pasteAfter(
      r'$picture = New-Object System.Drawing.Bitmap 40, 30; '
      r'[System.Drawing.Graphics]::FromImage($picture).Clear("Red"); '
      r'[System.Windows.Forms.Clipboard]::SetImage($picture)',
    );
    final codec = await ui.instantiateImageCodec(file!);
    final picture = (await codec.getNextFrame()).image;
    final pixels = await picture.toByteData();
    expect((picture.width, picture.height), (40, 30));
    expect(pixels!.getUint32(0), 0xFF0000FF);
    expect(
      await pasteAfter('[System.Windows.Forms.Clipboard]::SetText("4xA")'),
      isNull,
    );
    // Pasting is not made for a Mac yet.
  }, skip: skip || Platform.isMacOS);

  testWidgets('plays a match and keeps it on the computer', (tester) async {
    await app.main();
    final play = find.byKey(const ValueKey('corsair_quick_solo_button'));
    await _waitFor(tester, play);
    // The page is still coming in.
    await tester.pump(const Duration(seconds: 2));
    await _takePicture(tester, 'lobby');
    await tester.tap(play);
    await _waitFor(tester, find.byType(GameTableScreen));
    await tester.pump(const Duration(seconds: 5));
    await _takePicture(tester, 'match');

    final kept = LocalMatchStore(openAppStorage('corsair')).load(.soloBot);
    expect(kept, isNotNull);
  }, skip: skip);

  // These draw in another way than the other tests: an arrow that all of them
  // saw was not there, because the cards were exactly above each other.
  testWidgets('draws every arrow between two Leaders', (tester) async {
    final catalog = buildStarterCatalog();
    final start = GameEngine(catalog)
        .createMatch(
          matchId: 'arrow',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    final (own, other) = (
      start.p1.leader.instanceId,
      start.p2.leader.instanceId,
    );
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    final looks = PlayerLooks(MemoryAppStorage());
    addTearDown(looks.dispose);
    await cubit.joinOnlineMatch(matchId: 'arrow');
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          brightness: .dark,
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      ),
    );
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          start.copyWith(
            activePlayer: .p2,
            phase: .main,
            clearPrompt: true,
            battle: ActiveBattle(
              attackerSeat: .p2,
              attackerInstanceId: other,
              defenderSeat: .p1,
              targetInstanceId: own,
              step: .counter,
            ),
          ),
          .p1,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    final arrow = find.byType(AttackArrow);
    await _waitFor(tester, arrow);
    await tester.pump(const Duration(seconds: 2));

    Offset middleOf(String id) =>
        tester.getCenter(find.byKey(ValueKey('corsair_card_$id')));
    final (from, to) = (middleOf(other), middleOf(own));
    expect((from.dx - to.dx).abs(), lessThan(1));
    for (final style in ArrowStyle.values) {
      looks.look = PlayerLook(theirArrow: style);
      await tester.pump(const Duration(milliseconds: 500));
      await _takePicture(tester, 'arrow-${style.name}');
      final layer = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: arrow, matching: find.byType(RepaintBoundary)),
      );
      await tester.pump(); // It moves, so it has to be painted right before.
      final picture = await layer.toImage();
      final pixels = (await picture.toByteData())!.buffer.asUint8List();
      final width = picture.width;
      picture.dispose();
      // How many of the rows between the cards have something solid.
      final (top, bottom) = (from.dy.ceil() + 30, to.dy.floor() - 30);
      var rows = 0;
      for (var y = top; y < bottom; y++) {
        for (var x = 0; x < width; x++) {
          if (pixels[(y * width + x) * 4 + 3] > 250) {
            rows++;
            break;
          }
        }
      }
      expect(
        rows / (bottom - top),
        // There are gaps between dashes.
        greaterThan(style == .map ? 0.5 : 0.9),
        reason: style.name,
      );
    }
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
    await _takePicture(tester, 'settings');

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
      final isSignedIn = headers.value('cookie') == 'session=ana-1';
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        sockets.add(headers.value('cookie'));
        response.statusCode = 503;
      } else if (headers.value('origin') != 'http://localhost:8080') {
        response.statusCode = 403;
      } else if (uri.path == signIn.path) {
        signIns++;
        response.headers.set(
          'set-cookie',
          'session=ana-1; Max-Age=600; Secure',
        );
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
    // A Mac keeps it in a folder that nobody else can open.
    if (Platform.isWindows) {
      // What is encrypted has any letters by chance, but never a hyphen.
      expect(storage.read('session'), isNot(contains('ana-1')));
    } else {
      final folder = Directory(
        '${Platform.environment['HOME']}/Library/Application Support/Realm/corsair',
      );
      expect(folder.statSync().modeString(), 'rwx------');
    }

    await app.main();
    // Only somebody who is signed in listens for news.
    for (var i = 0; i < 300 && sockets.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(sockets.firstOrNull, 'session=ana-1');
    expect(signIns, 1);
    await _takePicture(tester, 'signed-in');
  }, skip: skip);
}

/// A WAV file with nothing to hear.
Uint8List _silence({required int seconds}) {
  const rate = 8000;
  final size = rate * 2 * seconds;
  final head = ByteData(44)
    ..setUint32(4, 36 + size, .little)
    ..setUint32(16, 16, .little)
    ..setUint16(20, 1, .little)
    ..setUint16(22, 1, .little)
    ..setUint32(24, rate, .little)
    ..setUint32(28, rate * 2, .little)
    ..setUint16(32, 2, .little)
    ..setUint16(34, 16, .little)
    ..setUint32(40, size, .little);
  for (final (at, name) in [
    (0, 'RIFF'),
    (8, 'WAVE'),
    (12, 'fmt '),
    (36, 'data'),
  ]) {
    head.buffer.asUint8List().setAll(at, ascii.encode(name));
  }
  return Uint8List.fromList([...head.buffer.asUint8List(), ...Uint8List(size)]);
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
  File('$folder/${Platform.operatingSystem}-$name.png')
      .writeAsBytesSync(Uint8List.sublistView(bytes!));
}
