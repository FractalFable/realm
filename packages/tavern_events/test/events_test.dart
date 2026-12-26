import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events/src/ui/events_strings.dart';
import 'package:tavern_events/tavern_events.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

LocalizedText _text(String en, [String? sl]) =>
    LocalizedText({'en': en, 'sl': ?sl});

EventDto _event(String id, DateTime day, {PhotoDto? photo, int? endsAt}) =>
    EventDto(
      id: id,
      title: _text('Event $id', 'Dogodek $id'),
      description: _text('Bring friends.'),
      time: EventTime(day: day, startsAt: 20 * 60, endsAt: endsAt),
      photo: photo,
      isPublished: true,
    );

final _all = EventsDto(
  events: [
    _event('old', DateTime(2026, 12, 29), endsAt: 23 * 60),
    _event(
      'quiz',
      DateTime(2026, 12, 30),
      photo: const PhotoDto(id: 'q', width: 1600, height: 900),
      endsAt: 60,
    ),
    _event('band', DateTime(2027, 1, 2)),
  ],
  galleries: [
    GalleryDto(
      id: 'autumn',
      title: _text('Autumn', 'Jesen'),
      photos: [
        for (var i = 1; i <= 3; i++) PhotoDto(id: 'a$i', width: 4, height: 3),
      ],
      isPublished: true,
    ),
  ],
);

Finder _control(String name) => find.byKey(ValueKey('tavern_events_$name'));

void main() {
  late DateTime now;
  setUp(() => now = DateTime(2026, 12, 30, 18));

  Future<EventsCubit> pump(
    WidgetTester tester,
    FakeEventRepository repository, {
    String languageCode = 'en',
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = EventsCubit(repository);
    addTearDown(cubit.close);
    await cubit.load();
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: RealmPage(
            child: Center(
              child: EventsButton(languageCode: languageCode, clock: () => now),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(_control(name));
    await tester.pumpAndSettle();
  }

  testWidgets('shows what is coming, and when', (tester) async {
    await pump(tester, FakeEventRepository(Ok(_all)));
    expect(find.text('Events and photos'), findsOneWidget);
    await tap(tester, 'button');
    expect(find.text('Event old'), findsNothing);
    expect(find.text('Today, 20:00–01:00'), findsOneWidget);
    expect(find.text('Event quiz'), findsOneWidget);
    expect(find.text('Saturday 2 January, 20:00'), findsOneWidget);
    expect(find.text('Bring friends.'), findsNWidgets(2));
    await tap(tester, 'back_button');
    expect(_control('button'), findsOneWidget);
  });

  testWidgets('leaves an event out as soon as it is over', (tester) async {
    await pump(
      tester,
      FakeEventRepository(
        Ok(
          EventsDto(
            events: [_event('quiz', DateTime(2026, 12, 30), endsAt: 60)],
            galleries: const [],
          ),
        ),
      ),
    );
    expect(find.text('Events'), findsOneWidget);
    now = DateTime(2026, 12, 31, 0, 59);
    await tester.pump(const Duration(minutes: 1));
    expect(_control('button'), findsOneWidget);
    now = DateTime(2026, 12, 31, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(_control('button'), findsNothing);
  });

  testWidgets('keeps up with the time while it is open', (tester) async {
    await pump(tester, FakeEventRepository(Ok(_all)));
    await tap(tester, 'button');
    now = DateTime(2026, 12, 31, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Event quiz'), findsNothing);
    now = DateTime(2027);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Tomorrow, 20:00'), findsOneWidget);
  });

  testWidgets('takes no space without events, or without a server', (
    tester,
  ) async {
    final repository = FakeEventRepository();
    final cubit = await pump(tester, repository);
    expect(tester.getSize(find.byType(EventsButton)).height, 0);
    repository.result = Err(ApiError(code: .networkError, message: 'Offline.'));
    await cubit.load();
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(EventsButton)).height, 0);
  });

  testWidgets('looks for news when it opens, and keeps what it has', (
    tester,
  ) async {
    final repository = FakeEventRepository(Ok(_all));
    await pump(tester, repository);
    repository.result = Err(ApiError(code: .networkError, message: 'Offline.'));
    await tap(tester, 'button');
    expect(find.text('Event quiz'), findsOneWidget);
    await tap(tester, 'back_button');
    repository.result = Ok(EventsDto(events: const [], galleries: const []));
    await tap(tester, 'button');
    expect(find.textContaining('nothing here'), findsOneWidget);
  });

  testWidgets('shows the photos of a gallery one after the other', (
    tester,
  ) async {
    await pump(
      tester,
      FakeEventRepository(
        Ok(EventsDto(events: const [], galleries: _all.galleries)),
      ),
    );
    expect(find.text('Photos'), findsOneWidget);
    await tap(tester, 'button');
    await tap(tester, 'photo_a2');
    expect(find.text('2 / 3'), findsOneWidget);
    await tap(tester, 'next_button');
    expect(find.text('3 / 3'), findsOneWidget);
    expect(
      tester.widget<RealmIconButton>(_control('next_button')).onPressed,
      null,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await tap(tester, 'close_button');
    expect(_control('viewer'), findsNothing);
  });

  testWidgets('Escape closes a photo, and its title is heard', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      FakeEventRepository(
        Ok(EventsDto(events: const [], galleries: _all.galleries)),
      ),
    );
    await tap(tester, 'button');
    await tap(tester, 'photo_a2');
    final title = find.descendant(
      of: _control('viewer'),
      matching: find.text(_all.galleries.first.title.resolve('en')),
    );
    expect(tester.getSemantics(title).flagsCollection.namesRoute, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_control('viewer'), findsNothing);
    semantics.dispose();
  });

  testWidgets('speaks Slovenian', (tester) async {
    await pump(tester, FakeEventRepository(Ok(_all)), languageCode: 'sl');
    await tap(tester, 'button');
    expect(find.text('Dogodki in fotografije'), findsOneWidget);
    expect(find.text('Danes, 20:00–01:00'), findsOneWidget);
    expect(find.text('Sobota 2. januar, 20:00'), findsOneWidget);
    expect(find.text('Dogodek band'), findsOneWidget);
  });

  testWidgets('has its texts and dates in every language', (tester) async {
    for (final (language, title, today, saturday) in [
      (GuestLanguage.en, 'Events and photos', 'Today', 'Saturday 2 January'),
      (GuestLanguage.sl, 'Dogodki in fotografije', 'Danes', 'Sobota 2. januar'),
      (
        GuestLanguage.de,
        'Veranstaltungen und Fotos',
        'Heute',
        'Samstag, 2. Januar',
      ),
      (GuestLanguage.it, 'Eventi e foto', 'Oggi', 'Sabato 2 gennaio'),
      (
        GuestLanguage.hr,
        'Događanja i fotografije',
        'Danas',
        'Subota, 2. siječnja',
      ),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        FakeEventRepository(Ok(_all)),
        languageCode: language.name,
        size: const Size(320, 568),
      );
      await tap(tester, 'button');
      expect(find.text(title), findsOneWidget);
      expect(find.text('$today, 20:00–01:00'), findsOneWidget);
      expect(find.text('$saturday, 20:00'), findsOneWidget);
    }
    expect(EventsStrings.values, hasLength(GuestLanguage.values.length));
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }
      }

      await pump(
        tester,
        FakeEventRepository(Ok(_all)),
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await check();
      await tap(tester, 'button');
      await check();
      await tester.scrollUntilVisible(_control('photo_a3'), 200);
      await tester.pumpAndSettle();
      await check();
      expect(find.bySemanticsLabel('Autumn, photo 3 / 3'), findsOneWidget);
      await tap(tester, 'photo_a3');
      await check();
      semantics.dispose();
    });
  }
}
