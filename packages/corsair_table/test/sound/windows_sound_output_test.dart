import 'package:corsair_table/src/sound/sound_output.dart';
import 'package:corsair_table/src/sound/table_sound.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> calls;

  void answer(Future<Object?> Function(MethodCall call)? handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(WindowsSoundOutput.channel, handler);

  setUp(() {
    calls = [];
    answer((call) async {
      final name = (call.arguments as Map?)?['name'];
      calls.add(name == null ? call.method : '${call.method} $name');
      return null;
    });
  });
  tearDown(() => answer(null));

  Iterable<String> played() => calls.where((call) => !call.startsWith('load'));

  testWidgets('loads every sound once', (tester) async {
    await tester.runAsync(() async {
      final output = WindowsSoundOutput()
        ..prepare()
        ..prepare();
      while (calls.length < TableSound.values.length) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      output.prepare();
    });
    expect(calls, [
      for (final sound in TableSound.values) 'load ${sound.name}',
    ]);
  });

  testWidgets('plays at once or later, unless it is stopped', (tester) async {
    const later = Duration(milliseconds: 200);
    final output = WindowsSoundOutput()
      ..play(.hit, volume: 1, after: .zero)
      ..play(.damage, volume: 1, after: later);
    await tester.pump();
    expect(played(), ['play hit']);
    await tester.pump(later);
    expect(played(), ['play hit', 'play damage']);

    output
      ..play(.win, volume: 1, after: later)
      ..stop(onlyWaiting: true);
    await tester.pump(later);
    expect(played(), ['play hit', 'play damage']);

    output.stop();
    await tester.pump();
    expect(played().last, 'stop');
  });

  testWidgets('goes on where nothing can be played', (tester) async {
    answer((_) => throw PlatformException(code: 'no_device'));
    WindowsSoundOutput().play(.tap, volume: 1, after: .zero);
    await tester.pump();
    answer(null);
    WindowsSoundOutput().play(.tap, volume: 1, after: .zero);
    await tester.pump();
  });
}
