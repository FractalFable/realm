import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_features_admin/tavern_features_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

Finder _control(String name) =>
    find.byKey(ValueKey('tavern_features_admin_$name'));

Future<void> _pump(
  WidgetTester tester,
  FeatureRepository repository, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final cubit = FeaturesCubit(repository, onChanged: () {}, onRefused: () {});
  addTearDown(cubit.close);
  unawaited(cubit.load());
  await tester.pumpWidget(
    MaterialApp(
      theme: buildRealmTheme(
        AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
      ),
      home: Scaffold(
        body: BlocProvider.value(value: cubit, child: const FeaturesScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(_control(name));
  await tester.pumpAndSettle();
  await tester.tap(_control(name));
  await tester.pumpAndSettle();
}

void main() {
  late FakeFeatureRepository repository;
  setUp(() => repository = FakeFeatureRepository());
  final offline = ApiError(code: .networkError, message: 'Offline.');
  bool isOn(WidgetTester tester, TavernFeature feature) =>
      tester.widget<SwitchListTile>(_control('${feature.name}_switch')).value;
  bool canSwitch(WidgetTester tester, TavernFeature feature) =>
      tester
          .widget<SwitchListTile>(_control('${feature.name}_switch'))
          .onChanged !=
      null;

  testWidgets('turns features on and off', (tester) async {
    await _pump(tester, repository);
    expect(isOn(tester, .events), isTrue);
    expect(isOn(tester, .songRequests), isFalse);
    await _tap(tester, 'events_switch');
    await _tap(tester, 'songRequests_switch');
    expect(isOn(tester, .events), isFalse);
    expect(isOn(tester, .songRequests), isTrue);
    expect(repository.features.wanted, {
      TavernFeature.onlineOrdering,
      TavernFeature.itemOptions,
      TavernFeature.trivia,
      TavernFeature.songRequests,
    });
  });

  testWidgets('shows at once what a switch will be', (tester) async {
    await _pump(tester, repository);
    final answer = Completer<void>();
    repository.delay = answer.future;
    await _tap(tester, 'events_switch');
    expect(isOn(tester, .events), isFalse);
    expect(canSwitch(tester, .trivia), isFalse);
    answer.complete();
    await tester.pumpAndSettle();
    expect(isOn(tester, .events), isFalse);
    expect(canSwitch(tester, .trivia), isTrue);
  });

  testWidgets('says so when a change fails', (tester) async {
    await _pump(tester, repository);
    repository.errors.add(offline);
    await _tap(tester, 'events_switch');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(isOn(tester, .events), isTrue);
  });

  testWidgets('what needs ordering waits for it', (tester) async {
    await _pump(tester, repository);
    await _tap(tester, 'venueCode_switch');
    await _tap(tester, 'onlineOrdering_switch');
    expect(canSwitch(tester, .takeaway), isFalse);
    expect(canSwitch(tester, .venueCode), isFalse);
    expect(isOn(tester, .venueCode), isFalse);
    expect(find.textContaining('Needs ordering'), findsNWidgets(2));
    await _tap(tester, 'onlineOrdering_switch');
    expect(isOn(tester, .venueCode), isTrue);
  });

  testWidgets('reservations share the time zone, and need no ordering', (
    tester,
  ) async {
    await _pump(tester, repository, size: const Size(390, 1600));
    await _tap(tester, 'onlineOrdering_switch');
    await _tap(tester, 'reservations_switch');
    await tester.enterText(_control('time_zone_field'), 'Europe/London');
    await _tap(tester, 'save_button');
    expect(isOn(tester, .reservations), isTrue);
    expect(repository.requests.last.feature, TavernFeature.reservations);
    await _tap(tester, 'onlineOrdering_switch');
    await _tap(tester, 'takeaway_switch');
    expect(_control('dialog'), findsNothing); // It is known already.
    expect(find.text('Europe/London'), findsNWidgets(2));
  });

  testWidgets('late checklists ask for the time zone too', (tester) async {
    await _pump(tester, repository, size: const Size(390, 1600));
    await _tap(tester, 'lateChecklists_switch');
    await tester.enterText(_control('time_zone_field'), 'Europe/London');
    await _tap(tester, 'save_button');
    expect(isOn(tester, .lateChecklists), isTrue);
    expect(find.text('Europe/London'), findsOneWidget);
  });

  testWidgets('asks for the time zone before takeaway', (tester) async {
    await _pump(tester, repository);
    await _tap(tester, 'takeaway_switch');
    await _tap(tester, 'save_button');
    expect(find.textContaining('no such time zone'), findsOneWidget);
    await tester.enterText(_control('time_zone_field'), 'europe/london');
    repository.errors.add(
      ApiError(
        code: .validationFailed,
        message: 'No.',
        fieldErrors: const {'timeZone': 'No.'},
      ),
    );
    await _tap(tester, 'save_button');
    expect(_control('error'), findsOneWidget);
    await tester.enterText(_control('time_zone_field'), ' Europe/London ');
    await _tap(tester, 'save_button');
    expect(_control('dialog'), findsNothing);
    expect(isOn(tester, .takeaway), isTrue);
    expect(find.text('Europe/London'), findsOneWidget);
    // The next time it is known already.
    await _tap(tester, 'takeaway_switch');
    expect(find.text('Europe/London'), findsNothing);
    await _tap(tester, 'takeaway_switch');
    expect(_control('dialog'), findsNothing);
    expect(isOn(tester, .takeaway), isTrue);
  });

  testWidgets('leaves takeaway off if the form is cancelled', (tester) async {
    await _pump(tester, repository);
    await _tap(tester, 'takeaway_switch');
    await _tap(tester, 'cancel_button');
    expect(isOn(tester, .takeaway), isFalse);
    expect(repository.requests, isEmpty);
  });

  testWidgets('asks where to forecast the weather, and can change it', (
    tester,
  ) async {
    await _pump(tester, repository);
    await _tap(tester, 'weather_switch');
    await tester.enterText(_control('place_field'), '46,05 14,5');
    await _tap(tester, 'save_button');
    expect(find.textContaining('Enter two numbers'), findsOneWidget);
    await tester.enterText(_control('place_field'), '46.05, 14.5');
    await _tap(tester, 'save_button');
    expect(find.text('46.05, 14.5 · MET Norway (worldwide)'), findsOneWidget);
    await _tap(tester, 'weather_change_button');
    expect(find.text('Save'), findsOneWidget);
    await _tap(tester, 'source_arso');
    await _tap(tester, 'save_button');
    expect(find.text('46.05, 14.5 · ARSO (Slovenia)'), findsOneWidget);
    expect(repository.features.weatherSource, WeatherSource.arso);
  });

  testWidgets('offers no weather service that the server cannot use', (
    tester,
  ) async {
    repository.features = FeaturesDto(
      wanted: const {.weather},
      timeZone: null,
      weatherPlace: WeatherPlace.tryParse('46.05, 14.5'),
      weatherSource: .metNorway,
      usableWeatherSources: const {.arso},
    );
    await _pump(tester, repository);
    expect(isOn(tester, .weather), isFalse);
    await _tap(tester, 'weather_switch');
    expect(_control('source_metNorway'), findsNothing);
    await _tap(tester, 'save_button');
    expect(isOn(tester, .weather), isTrue);
    expect(repository.features.weatherSource, WeatherSource.arso);
  });

  testWidgets('closes the form when the server refuses the person', (
    tester,
  ) async {
    await _pump(tester, repository);
    await _tap(tester, 'takeaway_switch');
    await tester.enterText(_control('time_zone_field'), 'Europe/London');
    repository.errors.add(ApiError(code: .forbidden, message: 'No.'));
    await _tap(tester, 'save_button');
    expect(_control('dialog'), findsNothing);
  });

  testWidgets('offers to try again when nothing comes', (tester) async {
    repository.errors.add(offline);
    await _pump(tester, repository);
    await _tap(tester, 'retry_button');
    expect(isOn(tester, .events), isTrue);
  });

  testWidgets('looks right and is accessible, also in the form', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final (brightness, seed, size) in const [
      (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
      (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
      (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
    ]) {
      repository = FakeFeatureRepository();
      await _pump(
        tester,
        repository,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await check();
      await _tap(tester, 'weather_switch');
      await check();
      await tester.enterText(_control('place_field'), '46.05, 14.5');
      await _tap(tester, 'save_button');
      await check();
    }
    handle.dispose();
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await _pump(tester, repository);
    expect(find.text('Funkcije'), findsOneWidget);
    expect(find.text('Glasbene želje'), findsOneWidget);
  });
}
