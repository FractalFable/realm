import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_branding/tavern_branding.dart';
import 'package:tavern_core/tavern_core.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_branding_$name'));

void main() {
  late FakeBrandingRepository repository;
  late FakeLogoPicker picker;
  setUp(() {
    repository = FakeBrandingRepository(
      VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C),
    );
    picker = FakeLogoPicker();
  });
  final offline = ApiError(code: .networkError, message: 'Offline.');

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 1800),
    double textScale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    final cubit = BrandingCubit(repository, onChanged: () {}, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: BlocProvider.value(
              value: cubit,
              child: BrandingScreen(
                picker: picker,
                heading: (branding) => Text(
                  '${branding.name}|${branding.tagline}|'
                  '${branding.logoUrl != null}',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  String? error(WidgetTester tester) => _key('error').evaluate().isEmpty
      ? null
      : tester.widget<Text>(_key('error')).data;

  /// The main color of the light preview.
  Color previewed(WidgetTester tester) =>
      Theme.of(tester.element(find.text('Order').first)).colorScheme.primary;

  testWidgets('shows what a change does before it is saved', (tester) async {
    await pump(tester);
    expect(find.text('Example Venue|null|false'), findsNWidgets(2));
    final before = previewed(tester);
    await tester.enterText(_key('name_field'), 'Second Venue');
    await tester.enterText(_key('tagline_field'), ' Since 1900 ');
    await tap(tester, 'color_4');
    expect(find.text('Second Venue|Since 1900|false'), findsNWidgets(2));
    expect(find.text('#1B5E20'), findsOneWidget);
    final green = previewed(tester);
    expect(green, isNot(before));
    // Halfway through typing another one.
    await tester.enterText(_key('color_field'), '#1a4');
    await tester.pumpAndSettle();
    expect(previewed(tester), green);
    expect(repository.branding.name, 'Example Venue');

    await tester.enterText(_key('color_field'), '1a4f8b');
    await tap(tester, 'save_button');
    expect(find.textContaining('Saved.'), findsOneWidget);
    expect(
      repository.branding,
      VenueBranding(
        name: 'Second Venue',
        primaryColorArgb: 0xFF1A4F8B,
        tagline: 'Since 1900',
      ),
    );
    await tester.enterText(_key('tagline_field'), ' ');
    await tap(tester, 'save_button');
    expect(repository.branding.tagline, isNull);
  });

  testWidgets('does not send what is not valid', (tester) async {
    await pump(tester);
    await tester.enterText(_key('name_field'), ' ');
    await tester.enterText(_key('tagline_field'), 'a' * 101);
    await tester.enterText(_key('color_field'), 'red');
    await tap(tester, 'save_button');
    expect(find.text('Enter a name of up to 60 characters.'), findsOneWidget);
    expect(find.text('Enter up to 100 characters.'), findsOneWidget);
    expect(find.text('Enter a code such as #6B2D5C.'), findsOneWidget);
    expect(repository.branding.name, 'Example Venue');
  });

  testWidgets('on a phone, shows what is wrong, and when it is right', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 700));
    await tester.enterText(_key('color_field'), 'red');
    await tap(tester, 'save_button');
    final wrong = find.text('Enter a code such as #6B2D5C.');
    expect(tester.getRect(wrong).bottom, lessThan(700));
    expect(tester.getRect(wrong).top, greaterThan(0));
    await tap(tester, 'color_2');
    expect(wrong, findsNothing);

    picker.file = const FakeLogoFile(isReadable: false);
    await tap(tester, 'choose_logo_button');
    final gap =
        tester.getRect(_key('error')).top -
        tester.getRect(_key('choose_logo_button')).bottom;
    expect(gap, inInclusiveRange(0, 40));
  });

  testWidgets('nothing changes while it is being saved', (tester) async {
    await pump(tester);
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('color_4'));
    await tester.tap(_key('save_button'));
    await tester.pump();
    await tester.tap(_key('color_1'));
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('#1B5E20'), findsOneWidget);
    expect(repository.branding.primaryColorArgb, 0xFF1B5E20);
  });

  testWidgets('a new logo and a failed save keep what was typed', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(_key('name_field'), 'Second Venue');
    await tap(tester, 'choose_logo_button');
    expect(find.text('Second Venue|null|true'), findsNWidgets(2));
    expect(repository.branding.name, 'Example Venue');

    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(error(tester), contains('could not reach the server'));
    await tap(tester, 'save_button');
    expect(error(tester), isNull);
    expect(repository.branding.name, 'Second Venue');
    expect(repository.branding.logoUrl, isNotNull);

    await tap(tester, 'remove_logo_button');
    expect(repository.branding.logoUrl, isNull);
    expect(_key('remove_logo_button'), findsNothing);
  });

  testWidgets('says when a file is not a picture', (tester) async {
    picker.file = const FakeLogoFile(isReadable: false);
    await pump(tester);
    await tap(tester, 'choose_logo_button');
    expect(error(tester), contains('cannot be read'));
    picker.file = null; // They close the window.
    await tap(tester, 'choose_logo_button');
    expect(repository.branding.logoUrl, isNull);
  });

  testWidgets('tries again', (tester) async {
    repository.errors.add(offline);
    await pump(tester);
    await tap(tester, 'retry_button');
    expect(_key('name_field'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Podoba lokala'), findsOneWidget);
    expect(find.byTooltip('Slivova'), findsOneWidget);
  });

  for (final (brightness, seed, size, textScale) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844), 1.0),
    (Brightness.dark, 0xFF6B2D5C, const Size(1280, 800), 1.0),
    (Brightness.light, 0xFFFFD54F, const Size(1280, 800), 1.0),
    (Brightness.dark, 0xFFFFD54F, const Size(320, 640), 2.0),
  ]) {
    testWidgets('is accessible: $brightness, $seed, $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
      );
      for (final part in ['name_field', 'color_field', 'save_button']) {
        await tester.ensureVisible(_key(part));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
      semantics.dispose();
    });
  }
}
