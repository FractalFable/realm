import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_events_admin/src/ui/events_admin_strings.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';

import '../sample_events.dart';
import 'pump_events.dart';

void main() {
  late FakeEventAdminRepository repository;
  setUp(() => repository = sampleRepository());

  testWidgets('shows what is coming, and what is over behind a tap', (
    tester,
  ) async {
    await pumpEvents(tester, repository);
    expect(
      find.text('Thursday, December 31, 2026, 20:00–23:00'),
      findsOneWidget,
    );
    expect(
      find.text('Saturday, January 9, 2027, 20:00\nHidden from guests'),
      findsOneWidget,
    );
    expect(find.text('Summer party'), findsNothing);
    await tap(tester, 'past');
    expect(find.text('Summer party'), findsOneWidget);
  });

  testWidgets('asks before it deletes', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'menu_quiz');
    await tap(tester, 'delete');
    await tap(tester, 'cancel_button');
    expect(repository.events, hasLength(3));
    await tap(tester, 'menu_quiz');
    await tap(tester, 'delete');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'menu_quiz');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(control('open_quiz'), findsNothing);
  });

  testWidgets('can retry, and speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.errors.add(offline);
    await pumpEvents(tester, repository);
    expect(find.textContaining('ni dosegljiv'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('Kviz'), findsOneWidget);
    expect(find.text('četrtek, 31. 12. 2026, 20:00–23:00'), findsOneWidget);
    repository.events = [];
    await tap(tester, 'refresh_button');
    expect(find.textContaining('Nič ni načrtovano'), findsOneWidget);
  });

  test('explains every refusal of the server in both languages', () {
    for (final strings in EventsAdminStrings.values) {
      final texts = {
        for (final code in <ApiErrorCode>[
          .networkError,
          .conflict,
          .notFound,
          .internalError,
        ])
          strings.explain(ApiError(code: code, message: 'No.')),
      };
      expect(texts, hasLength(4));
    }
  });

  for (final (brightness, seed, size) in looks) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpEvents(
        tester,
        repository,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await expectAccessible(tester);
      await tap(tester, 'menu_quiz');
      await expectAccessible(tester);
      await tap(tester, 'delete');
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
