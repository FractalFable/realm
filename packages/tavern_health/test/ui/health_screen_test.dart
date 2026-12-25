import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_health/tavern_health.dart';

import '../sample_health.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_health_$name'));

void main() {
  late FakeHealthRepository repository;
  setUp(() => repository = FakeHealthRepository(healthy()));

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 1600),
    double textScale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    final cubit = HealthCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: BlocProvider.value(
              value: cubit,
              child: const HealthScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String name) =>
      (tester.widget<ListTile>(_key(name)).subtitle! as Text).data!;
  String summary(WidgetTester tester) =>
      tester.widget<Text>(_key('summary')).data!;

  testWidgets('says that nothing is wrong', (tester) async {
    await pump(tester);
    expect(summary(tester), 'No known problems.');
    expect(text(tester, 'server'), 'Running for 3 days');
    expect(text(tester, 'database'), 'Answers in < 1 ms, and takes up 13 MB');
    expect(text(tester, 'backup'), 'The last one was made 5 hours ago.');
    // It failed once, but works again.
    expect(text(tester, 'payments'), 'Worked 5 minutes ago');
    expect(text(tester, 'till'), 'Not set up');
    expect(text(tester, 'assistant'), 'Set up, but not used yet');
  });

  testWidgets('says what is wrong, and checks again', (tester) async {
    repository.health = ailing();
    await pump(tester);
    expect(summary(tester), '4 things need attention.');
    expect(text(tester, 'database'), startsWith('It is slow.'));
    expect(text(tester, 'backup'), startsWith('There is no backup'));
    expect(
      text(tester, 'payments'),
      'The service cannot be reached.\ngate answered with 503.\n'
      'Failed 1 minute ago\nWorked 3 hours ago',
    );
    expect(text(tester, 'till'), contains('cannot be read'));

    repository.health = ailing(
      lastBackupAt: now.subtract(const Duration(hours: 50)),
    );
    await tester.tap(_key('refresh_button'));
    await tester.pumpAndSettle();
    expect(
      text(tester, 'backup'),
      'The last one was made 2 days ago.\n'
      'There should be one every day. Look at the backup service.',
    );
  });

  testWidgets('tells a server that is away from one without its database', (
    tester,
  ) async {
    repository.errors.addAll([
      offline,
      ApiError(code: .internalError, message: 'Oops.'),
      ApiError(code: .notFound, message: 'What?'),
    ]);
    await pump(tester);
    expect(text(tester, 'failure'), contains('cannot be reached'));
    await tester.tap(_key('refresh_button'));
    await tester.pumpAndSettle();
    expect(text(tester, 'failure'), contains('database may be down'));
    await tester.tap(_key('refresh_button'));
    await tester.pumpAndSettle();
    expect(text(tester, 'failure'), 'The server could not be checked.');
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.health = ailing(
      lastBackupAt: now.subtract(const Duration(hours: 50)),
    );
    await pump(tester);
    expect(summary(tester), '4 stvari potrebujejo pozornost.');
    expect(text(tester, 'server'), 'Teče že 3 dni');
    expect(text(tester, 'backup'), contains('pred 2 dnevoma'));
    expect(text(tester, 'payments'), endsWith('Delovalo pred 3 urami'));
  });

  for (final (brightness, seed, size, textScale) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844), 1.0),
    (Brightness.dark, 0xFF6B2D5C, const Size(1280, 800), 1.0),
    (Brightness.light, 0xFFFFD54F, const Size(1280, 800), 1.0),
    (Brightness.dark, 0xFFFFD54F, const Size(320, 640), 2.0),
  ]) {
    testWidgets('is accessible: $brightness, $seed, $size', (tester) async {
      final semantics = tester.ensureSemantics();
      repository.health = ailing();
      await pump(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
      );
      for (final part in ['summary', 'backup', 'till']) {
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
