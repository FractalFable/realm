import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_weather/tavern_weather.dart';

import 'sample_weather.dart';

final _offline = ApiError(code: .serviceUnavailable, message: 'Down.');

Finder _key(String name) => find.byKey(ValueKey('tavern_weather_$name'));

void main() {
  late FakeWeatherRepository repository;
  late WeatherCubit cubit;
  var refusals = 0;
  setUp(() {
    refusals = 0;
    repository = FakeWeatherRepository([
      for (var hour = 8; hour < 24; hour++)
        weather(hour, kind: .rain, temperature: hour / 2, precipitation: 0.15),
    ]);
    cubit = WeatherCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: Column(
              children: [
                for (final (i, name) in ['Monday', 'Tuesday'].indexed)
                  WeatherDayButton(
                    day: monday.add(Duration(days: i)),
                    dayName: name,
                  ),
                const WeatherFooter(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows a day in short, and its hours on a tap', (tester) async {
    await pump(tester);
    expect(find.text('12° / 4° · 2.4 mm'), findsOneWidget);
    expect(_key('day_2'), findsNothing); // Nobody knows yet.
    expect(find.text('Weather · Example Weather'), findsOneWidget);
    await tester.tap(_key('day_1'));
    await tester.pumpAndSettle();
    expect(find.text('Monday'), findsOneWidget);
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('Rain · 0.1 mm · wind 18 km/h'), findsWidgets);
    await tester.tap(_key('close_button'));
    await tester.pumpAndSettle();
    expect(_key('dialog'), findsNothing);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('12° / 4° · 2,4 mm'), findsOneWidget);
    expect(find.text('Vreme · Example Weather'), findsOneWidget);
  });

  testWidgets('says so without a forecast, and tries again', (tester) async {
    repository.errors.add(_offline);
    await pump(tester);
    expect(find.textContaining('no weather forecast'), findsOneWidget);
    expect(_key('day_1'), findsNothing);
    await tester.tap(_key('retry_button'));
    await tester.pumpAndSettle();
    expect(_key('day_1'), findsOneWidget);
    expect(refusals, 0);
  });

  test('says when the server refuses the person, also late', () async {
    final late = Completer<void>();
    repository
      ..errors.add(ApiError(code: .unauthorized, message: 'No.'))
      ..delay = late.future;
    final load = cubit.load();
    await cubit.close();
    late.complete();
    await load;
    expect(refusals, 1);
    await cubit.load(); // Does nothing any more.
  });

  for (final (brightness, seed, size) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, const Size(1280, 800)),
    (Brightness.dark, 0xFFFFC107, const Size(390, 844)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      expect(
        find.bySemanticsLabel('Weather: Rain, 12° / 4°, 2.4 mm'),
        findsOneWidget,
      );
      await tester.tap(_key('day_1'));
      await tester.pumpAndSettle();
      await check();
      await tester.tap(_key('close_button'));
      repository.errors.add(_offline);
      await cubit.load();
      await tester.pumpAndSettle();
      await check();
      semantics.dispose();
    });
  }
}
