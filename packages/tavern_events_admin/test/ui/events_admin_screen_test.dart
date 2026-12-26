import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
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

  testWidgets('adds an event, and stays open on an error', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'add_button');
    await tap(tester, 'save_button');
    expect(
      find.text('Enter a title in at least one language.'),
      findsNWidgets(2),
    );
    expect(find.text('Enter a time such as 20:00.'), findsOneWidget);
    await tester.enterText(control('title_sl_field'), ' Koncert ');
    await tester.enterText(control('starts_field'), '21');
    await tester.enterText(control('ends_field'), '1.30');
    await tap(tester, 'day_button');
    await tester.tap(find.text('31'));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tap(tester, 'published_switch');
    repository.errors.add(full);
    await tap(tester, 'save_button');
    expect(find.textContaining('no room for more'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(control('save_dialog'), findsNothing);
    expect(
      repository.events.last,
      event(
        'new-1',
        const {'sl': 'Koncert'},
        startsAt: 21 * 60,
        endsAt: 90,
        isPublished: false,
      ),
    );
  });

  testWidgets('changes an event and keeps the rest of it', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'open_quiz');
    await tester.enterText(control('title_en_field'), 'Big quiz');
    await tester.enterText(control('ends_field'), '');
    await tap(tester, 'save_button');
    expect(
      repository.events[1],
      event(
        'quiz',
        const {'en': 'Big quiz', 'sl': 'Kviz'},
        description: const {'en': 'Teams of up to five.'},
        photo: samplePhoto,
      ),
    );
  });

  testWidgets('takes texts in more languages, and offers those in use', (
    tester,
  ) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'open_quiz');
    expect(control('title_de_field'), findsNothing);
    await tap(tester, 'add_de');
    expect(control('add_de'), findsNothing);
    await tester.enterText(control('title_de_field'), 'Quizabend');
    await tester.enterText(control('description_de_field'), 'x' * 1001);
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 1000 characters.'), findsOneWidget);
    await tester.enterText(control('description_de_field'), 'Zu fünft.');
    await tap(tester, 'save_button');
    expect(
      repository.events[1].title,
      LocalizedText(const {'en': 'Pub quiz', 'sl': 'Kviz', 'de': 'Quizabend'}),
    );
    expect(repository.events[1].description?.resolve('de'), 'Zu fünft.');

    // The venue writes German now, so the next form has it from the start.
    await tap(tester, 'add_button');
    expect(find.text('Title in German'), findsOneWidget);
    expect(control('title_it_field'), findsNothing);
  });

  testWidgets('refuses what the server would', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'open_quiz');
    await tester.enterText(control('title_en_field'), 'x' * 121);
    await tester.enterText(control('description_sl_field'), 'x' * 1001);
    await tester.enterText(control('ends_field'), '25');
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 120 characters.'), findsOneWidget);
    expect(find.text('Enter up to 1000 characters.'), findsOneWidget);
    expect(find.text('Enter a time such as 20:00.'), findsOneWidget);
  });

  testWidgets('takes no typing while it saves', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'open_quiz');
    await tester.enterText(control('title_en_field'), 'Trivia');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(control('save_button'));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);
    answer.complete();
    await tester.pumpAndSettle();
    expect(control('save_dialog'), findsNothing);
    expect(find.text('Trivia'), findsOneWidget);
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

  testWidgets('gives an event a photo, and takes it away', (tester) async {
    final picker = FakePhotoPicker();
    await pumpEvents(tester, repository, picker: picker);
    await tap(tester, 'menu_band');
    expect(control('removePhoto'), findsNothing);
    await tap(tester, 'choosePhoto');
    expect(picker.wasMultiple, isFalse);
    expect(control('upload_dialog'), findsNothing);
    expect(repository.events.last.photo, isNotNull);
    await tap(tester, 'menu_band');
    await tap(tester, 'removePhoto');
    await tap(tester, 'confirm_button');
    expect(repository.events.last.photo, isNull);
  });

  testWidgets('says so when a file is not a picture', (tester) async {
    final picker = FakePhotoPicker()
      ..files = const [FakePhotoFile(isReadable: false)];
    final semantics = tester.ensureSemantics();
    await pumpEvents(tester, repository, picker: picker);
    await tap(tester, 'menu_band');
    await tap(tester, 'choosePhoto');
    expect(find.textContaining('cannot read one file'), findsOneWidget);
    await expectAccessible(tester);
    expect(find.text('0 of 1 added.'), findsOneWidget);
    await tap(tester, 'close_button');
    expect(control('upload_dialog'), findsNothing);
    expect(repository.events.last.photo, isNull);
    semantics.dispose();
  });

  testWidgets('says why the server did not take a photo', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'menu_band');
    repository.errors.add(offline);
    await tap(tester, 'choosePhoto');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(find.text('0 of 1 added.'), findsOneWidget);
  });

  testWidgets('adds the photo also if the list changes meanwhile', (
    tester,
  ) async {
    final chosen = Completer<void>();
    final cubit = await pumpEvents(
      tester,
      repository,
      picker: _SlowPhotoPicker(chosen.future),
    );
    await tap(tester, 'menu_band');
    await tap(tester, 'choosePhoto');
    // The row with the menu goes for good.
    final answer = Completer<void>();
    repository.delay = answer.future;
    unawaited(cubit.load());
    await tester.pump();
    await tester.pump();
    expect(control('menu_band'), findsNothing);
    answer.complete();
    await tester.pumpAndSettle();
    chosen.complete();
    await tester.pumpAndSettle();
    expect(repository.events.last.photo, isNotNull);
    expect(control('upload_dialog'), findsNothing);
  });

  testWidgets('leaves it to the app when no longer an admin', (tester) async {
    await pumpEvents(tester, repository);
    await tap(tester, 'menu_quiz');
    await tap(tester, 'edit');
    repository.errors.add(forbidden);
    await tap(tester, 'save_button');
    expect(control('save_dialog'), findsNothing);
    expect(find.byKey(const ValueKey('realm_toast')), findsNothing);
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
      await tap(tester, 'cancel_button');
      await tap(tester, 'menu_quiz');
      await tap(tester, 'edit');
      await tester.enterText(control('starts_field'), '');
      await tap(tester, 'save_button'); // Shows an error.
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}

/// The person needs until [_chosen] to choose a photo.
class _SlowPhotoPicker(final Future<void> _chosen) implements PhotoPicker {
  @override
  Future<List<PhotoFile>> pick({required bool isMultiple}) async {
    await _chosen;
    return const [FakePhotoFile()];
  }
}
