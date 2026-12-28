import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_reservations/src/ui/reservation_strings.dart';
import 'package:tavern_reservations/tavern_reservations.dart';

void main() {
  late FakeReservationRepository repository;
  late ReservationTokenStore tokens;
  setUp(() {
    repository = FakeReservationRepository([
      ReservationDayDto(
        date: DateTime.utc(2026, 6, 19),
        times: const [1140, 1170],
      ),
      ReservationDayDto(
        date: DateTime.utc(2026, 6, 20),
        times: const [1170, 1200],
      ),
    ]);
    tokens = .inMemory();
  });

  Finder key(String name) => find.byKey(ValueKey('tavern_reservations_$name'));

  Future<void> pump(
    WidgetTester tester, {
    String language = 'en',
    bool takesNew = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 1200),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = MyReservationsCubit(repository, tokens);
    unawaited(cubit.refresh());
    addTearDown(cubit.close);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: RealmPage(
            child: ReservationButton(
              repository: repository,
              tokens: tokens,
              languageCode: language,
              takesNew: takesNew,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      // The list only builds what is near.
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
    }
    // Typing scrolls to the field.
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String field, String text) async {
    await tap(tester, key('${field}_field'));
    await tap(tester, find.text(text).last);
  }

  Future<void> fillIn(WidgetTester tester) async {
    await choose(tester, 'day', 'Fri 19 June');
    await choose(tester, 'time', '19:30');
    await choose(tester, 'guests', '4');
    await tester.enterText(key('name_field'), 'Ana Example');
    await tester.enterText(key('phone_field'), '+1 555 010 0123');
  }

  /// The page asks again and again while a reservation is open.
  Future<void> leave(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  testWidgets('a guest asks for a table, and cancels', (tester) async {
    await pump(tester);
    await tap(tester, key('button'));
    await tap(tester, key('send_button'));
    expect(find.text('Please choose.'), findsOneWidget);
    expect(find.textContaining('a short name'), findsOneWidget);
    expect(find.textContaining('such as +1'), findsOneWidget);
    expect(repository.sent, isEmpty);

    await fillIn(tester);
    await tap(tester, key('send_button'));
    final sent = repository.sent.single;
    expect((sent.at, sent.guests), (DateTime.utc(2026, 6, 19, 19, 30), 4));
    expect(find.text('Fri 19 June, 19:30 · 4 people'), findsOneWidget);
    expect(find.textContaining('Waiting for our staff'), findsOneWidget);
    expect(key('name_field'), findsNothing);

    await tap(tester, key('back_button'));
    expect(find.text('Reservation sent'), findsOneWidget);
    repository.answer(sent.token, .accepted);
    await tap(tester, key('button'));
    expect(find.textContaining('Confirmed'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    await tap(tester, key('cancel_no'));
    expect(find.textContaining('Confirmed'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    await tap(tester, key('cancel_yes'));
    expect(find.text('Cancelled'), findsOneWidget);
    expect(key('name_field'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a guest can leave an email address', (tester) async {
    repository.channels = {.email, .sms};
    await pump(tester, language: 'sl');
    await tap(tester, key('button'));
    await choose(tester, 'day', 'pet. 19. 6.');
    await choose(tester, 'time', '19:30');
    await tester.enterText(key('name_field'), 'Ana Example');
    await tester.enterText(key('phone_field'), '+1 555 010 0123');
    await tester.enterText(key('email_field'), 'ana@example');
    await tap(tester, key('send_button'));
    expect(find.textContaining('name@example.com'), findsOneWidget);
    expect(repository.sent, isEmpty);
    await tester.enterText(key('email_field'), 'ana@example.com');
    await tap(tester, key('send_button'));
    final sent = repository.sent.single;
    expect((sent.email, sent.language), ('ana@example.com', GuestLanguage.sl));
    await leave(tester);
  });

  for (final (channels, help, others) in const [
    (<MessageChannel>{}, null, 'Only our staff see your name'),
    ({MessageChannel.sms}, 'here and as a text message', 'The service that'),
    (
      {MessageChannel.email},
      'there too. You can leave it empty',
      'The service that',
    ),
    (MessageChannel.values, 'you get a text message', 'The service that'),
  ]) {
    testWidgets('says how the answer comes: $channels', (tester) async {
      repository.channels = channels.toSet();
      await pump(tester);
      await tap(tester, key('button'));
      final hasEmail = channels.contains(MessageChannel.email);
      expect(key('email_field'), hasEmail ? findsOneWidget : findsNothing);
      for (final text in const [
        'here and as a text message',
        'our answer there too. You can leave it empty',
        'you get a text message',
      ]) {
        expect(
          find.textContaining(text),
          help != null && text.endsWith(help) ? findsOneWidget : findsNothing,
        );
      }
      expect(find.textContaining(others), findsOneWidget);
    });
  }

  testWidgets('another day can have other times', (tester) async {
    await pump(tester);
    await tap(tester, key('button'));
    await fillIn(tester);
    await choose(tester, 'day', 'Sat 20 June');
    expect(find.text('19:30'), findsOneWidget);
    await choose(tester, 'time', '20:00');
    await choose(tester, 'day', 'Fri 19 June');
    expect(find.text('20:00'), findsNothing);
    await tap(tester, key('send_button'));
    expect(find.text('Please choose.'), findsOneWidget);
  });

  testWidgets('keeps what was typed when the wish is refused', (tester) async {
    await pump(tester);
    await tap(tester, key('button'));
    await fillIn(tester);
    repository.days = [repository.days.last];
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'No.',
        fieldErrors: const {'at': 'unavailable'},
      ),
    );
    await tap(tester, key('send_button'));
    expect(find.textContaining('no longer free'), findsOneWidget);
    expect(find.text('Ana Example'), findsOneWidget);
    expect(find.text('Fri 19 June'), findsNothing);
  });

  testWidgets('keeps what was typed when staff answer meanwhile', (
    tester,
  ) async {
    final token = OrderToken.random();
    tokens.add(token);
    repository.reservations[token] = MyReservationDto(
      token: token,
      at: DateTime.utc(2026, 6, 20, 20),
      guests: 2,
      status: .requested,
    );
    await pump(tester);
    await tap(tester, key('button'));
    await tap(tester, key('another_button'));
    await fillIn(tester);
    repository.answer(token, .declined);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.textContaining('no table for you'), findsOneWidget);
    expect(find.text('Ana Example'), findsOneWidget);
  });

  testWidgets('the form goes away once it turns out that the wish arrived', (
    tester,
  ) async {
    final token = OrderToken.random();
    tokens.add(token);
    repository.reservations[token] = MyReservationDto(
      token: token,
      at: DateTime.utc(2026, 6, 20, 20),
      guests: 2,
      status: .accepted,
    );
    await pump(tester);
    await tap(tester, key('button'));
    await tap(tester, key('another_button'));
    await fillIn(tester);
    final offline = ApiError(code: .networkError, message: 'Offline.');
    repository.errors.addAll([offline, offline]);
    await tap(tester, key('send_button'));
    expect(find.textContaining('never get it twice'), findsOneWidget);
    await repository.request(repository.sent.single);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Fri 19 June, 19:30 · 4 people'), findsOneWidget);
    expect(key('name_field'), findsNothing);
    await leave(tester);
  });

  testWidgets('the form goes away if the wish was found before its answer got '
      'lost', (tester) async {
    final token = OrderToken.random();
    tokens.add(token);
    repository.reservations[token] = MyReservationDto(
      token: token,
      at: DateTime.utc(2026, 6, 20, 20),
      guests: 2,
      status: .accepted,
    );
    await pump(tester);
    await tap(tester, key('button'));
    await tap(tester, key('another_button'));
    await fillIn(tester);
    final lost = Completer<void>();
    repository
      ..errors.add(ApiError(code: .networkError, message: 'Offline.'))
      ..delay = lost.future;
    await tap(tester, key('send_button'));
    repository.delay = null;
    await repository.request(repository.sent.single);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Fri 19 June, 19:30 · 4 people'), findsOneWidget);
    lost.complete();
    await tester.pumpAndSettle();
    expect(key('name_field'), findsNothing);
    await tap(tester, key('another_button'));
    expect(key('message'), findsNothing);
    await leave(tester);
  });

  testWidgets('says that a wish failed, also if an earlier one was found '
      'meanwhile', (tester) async {
    await pump(tester);
    await tap(tester, key('button'));
    await fillIn(tester);
    final offline = ApiError(code: .networkError, message: 'Offline.');
    repository.errors.addAll([offline, offline]);
    await tap(tester, key('send_button'));
    final first = repository.sent.single;
    await repository.request(first); // It did arrive.
    await choose(tester, 'time', '19:00');
    final slow = Completer<void>();
    repository
      ..errors.add(offline)
      ..delay = slow.future;
    await tap(tester, key('send_button'));
    repository.delay = null;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Fri 19 June, 19:30 · 4 people'), findsOneWidget);
    expect(find.text('Ana Example'), findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('never get it twice'), findsOneWidget);
    await tap(tester, key('send_button'));
    expect(find.text('Fri 19 June, 19:00 · 4 people'), findsOneWidget);
    expect(key('name_field'), findsNothing);
    expect(repository.reservations, hasLength(2));
    await leave(tester);
  });

  testWidgets('says that a wish may be lost, also after leaving the page', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, key('button'));
    await fillIn(tester);
    final slow = Completer<void>();
    repository
      ..errors.add(ApiError(code: .networkError, message: 'Offline.'))
      ..delay = slow.future;
    await tap(tester, key('send_button'));
    repository.delay = null;
    await tap(tester, key('back_button'));
    expect(find.textContaining('may not have reached us'), findsNothing);
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('may not have reached us'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('says that it could not cancel', (tester) async {
    await pump(tester);
    await tap(tester, key('button'));
    await fillIn(tester);
    await tap(tester, key('send_button'));
    await tap(tester, find.text('Cancel'));
    repository.errors.add(ApiError(code: .networkError, message: 'Offline.'));
    await tap(tester, key('cancel_yes'));
    expect(find.textContaining('Please try again'), findsOneWidget);
    expect(find.textContaining('Waiting for our staff'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('says when there are no times', (tester) async {
    repository.days = [];
    await pump(tester);
    repository.errors.add(ApiError(code: .networkError, message: 'Offline.'));
    await tap(tester, key('button'));
    await tap(tester, key('retry_button'));
    expect(find.textContaining('Please call us'), findsOneWidget);
  });

  for (final (GuestLanguage(name: language), day, people) in const [
    (GuestLanguage.en, 'Fri 19 June', '2 people'),
    (GuestLanguage.sl, 'pet. 19. 6.', '2 osebi'),
    (GuestLanguage.de, 'Fr., 19.6.', '2 Personen'),
    (GuestLanguage.it, 'ven 19/6', '2 persone'),
    (GuestLanguage.hr, 'pet., 19. 6.', '2 osobe'),
  ]) {
    testWidgets('speaks $language on a small phone', (tester) async {
      repository.channels = {.email, .sms};
      await pump(tester, language: language, size: const Size(320, 568));
      await tap(tester, key('button'));
      await tap(tester, key('send_button'));
      await choose(tester, 'day', day);
      await choose(tester, 'time', '19:00');
      await tester.enterText(key('name_field'), 'Ana');
      await tester.enterText(key('phone_field'), '555 010 0123');
      await tap(tester, key('send_button'));
      expect(find.text('$day, 19:00 · $people'), findsOneWidget);
      await leave(tester);
    });
  }

  test('has texts for every language, and counts people in it', () {
    expect(ReservationStrings.values.asNameMap().keys, [
      for (final language in GuestLanguage.values) language.name,
    ]);
    String people(GuestLanguage language, int count) =>
        ReservationStrings.fromCode(language.name).people(count);
    expect(people(.de, 1), '1 Person');
    expect(people(.it, 1), '1 persona');
    expect(
      [
        for (final count in const [1, 2, 4, 5, 12, 21, 22]) people(.hr, count),
      ],
      [
        ...['1 osoba', '2 osobe', '4 osobe', '5 osoba'],
        ...['12 osoba', '21 osoba', '22 osobe'],
      ],
    );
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

      repository.channels = {.email, .sms};
      final token = OrderToken.random();
      tokens.add(token);
      repository.reservations[token] = MyReservationDto(
        token: token,
        at: DateTime.utc(2026, 6, 19, 19),
        guests: 2,
        status: .accepted,
      );
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tap(tester, key('button'));
      await check();
      await tap(tester, key('another_button'));
      await check();
      await tap(tester, key('send_button'));
      await check();
      semantics.dispose();
      await leave(tester);
    });
  }

  testWidgets('a reservation is readable in large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final token = OrderToken.random();
    tokens.add(token);
    repository.reservations[token] = MyReservationDto(
      token: token,
      at: DateTime.utc(2026, 6, 19, 19),
      guests: 2,
      status: .accepted,
    );
    await pump(tester, language: 'de', size: const Size(320, 568));
    await tap(tester, key('button'));
    final title = tester.getSize(find.text('Fr., 19.6., 19:00 · 2 Personen'));
    expect(title.width, greaterThan(150));
    await tap(tester, find.byKey(ValueKey(('cancel', token))));
    await tap(tester, key('cancel_yes'));
    expect(repository.reservations[token]!.status, ReservationStatus.cancelled);
    await leave(tester);
  });
}
