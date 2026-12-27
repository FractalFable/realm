import 'dart:io';
import 'dart:ui' as ui;

import 'package:corsair/main.dart' as app;
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:realm_client/realm_client.dart';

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
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsOneWidget);
    }

    await app.main();
    final play = find.byKey(const ValueKey('corsair_quick_solo_button'));
    await waitFor(play);
    // The page is still coming in.
    await tester.pump(const Duration(seconds: 2));
    await _takePicture(tester, 'windows-lobby');
    await tester.tap(play);
    await waitFor(find.byType(GameTableScreen));
    await tester.pump(const Duration(seconds: 5));
    await _takePicture(tester, 'windows-match');

    final kept = LocalMatchStore(openAppStorage('corsair')).load(.soloBot);
    expect(kept, isNotNull);
  }, skip: skip);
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
