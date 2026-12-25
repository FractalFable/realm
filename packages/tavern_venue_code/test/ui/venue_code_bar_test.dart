import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_venue_code/tavern_venue_code.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');

Finder _key(String name) => find.byKey(ValueKey('tavern_venue_code_$name'));

void main() {
  late FakeVenueCodeRepository repository;
  setUp(() => repository = FakeVenueCodeRepository());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = VenueCodeCubit(repository, onRefused: () {});
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: const Align(alignment: .topCenter, child: VenueCodeBar()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('changes the code only after a question', (tester) async {
    await pump(tester);
    expect(find.text('7KQ4'), findsOneWidget);
    await tap(tester, 'change_button');
    await tap(tester, 'cancel_button');
    expect(find.text('7KQ4'), findsOneWidget);

    await tap(tester, 'change_button');
    repository.errors.add(_offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(_key('dialog'), findsNothing);
    expect(find.text('7KQ4'), findsNothing);
    expect(find.text(repository.code.code.value), findsOneWidget);
  });

  testWidgets('says when the code is not there, and tries again', (
    tester,
  ) async {
    repository.errors.add(_offline);
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('7KQ4'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Koda za goste'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.light, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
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
      await tap(tester, 'change_button');
      repository.errors.add(_offline);
      await tap(tester, 'confirm_button'); // Shows an error.
      await check();
      semantics.dispose();
    });
  }
}
