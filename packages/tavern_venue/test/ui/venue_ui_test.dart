import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_venue/tavern_venue.dart';

const _hoursButton = ValueKey('tavern_venue_hours_button');

OpeningPeriod _period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

final _hours = OpeningHoursDto(
  weekly: {
    Weekday.monday: [_period('00:00', '00:00')],
    Weekday.friday: [_period('10:00', '14:00'), _period('17:00', '02:00')],
  },
  specialDays: [
    SpecialDayDto(date: DateTime.utc(2026, 12, 20)),
    SpecialDayDto(
      date: DateTime.utc(2026, 12, 25),
      note: LocalizedText(const {'en': 'Christmas', 'sl': 'Božič'}),
    ),
  ],
);

final _offline = ApiError(code: .networkError, message: 'Offline.');

/// A black PNG of 600 x 40 pixels.
const _wideLogo =
    'iVBORw0KGgoAAAANSUhEUgAAAlgAAAAoAQAAAAAKoLmZAAAAGUlEQVR42u3BAQ0AAADCoP'
    'dPbQ8HFAAA8GIL4AABc5OK+QAAAABJRU5ErkJggg==';

/// Answers every request with [_wideLogo].
final class _LogoClient extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _LogoRequest();
}

final class _LogoRequest extends Fake implements HttpClientRequest {
  @override
  final HttpHeaders headers = _NoHeaders();

  @override
  Future<HttpClientResponse> close() async => _LogoResponse();
}

final class _NoHeaders extends Fake implements HttpHeaders {}

final class _LogoResponse extends Fake implements HttpClientResponse {
  final List<int> _bytes = base64Decode(_wideLogo);

  @override
  int get statusCode => 200;

  @override
  int get contentLength => _bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState => .notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(_bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

void main() {
  Future<void> pumpHours(
    WidgetTester tester, {
    ApiResult<OpeningHoursDto>? result,
    String language = 'en',
    DateTime? now,
    DateTime Function()? clock,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
  }) async {
    final cubit = OpeningHoursCubit(
      FakeVenueRepository(openingHours: [Future.value(result ?? Ok(_hours))]),
    );
    addTearDown(cubit.close);
    unawaited(cubit.load());
    final branding = VenueBranding(
      name: 'Example Venue',
      primaryColorArgb: seed,
      tagline: 'Good food and drinks',
    );
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildRealmTheme(branding, brightness: brightness),
        home: Scaffold(
          appBar: AppBar(title: VenueTitle(branding: branding)),
          body: BlocProvider.value(
            value: cubit,
            child: OpeningHoursButton(
              languageCode: language,
              clock: clock ?? () => now ?? DateTime(2026, 12, 18, 12),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets("shows today's hours and the whole week", (tester) async {
    await pumpHours(tester);
    expect(find.text('Good food and drinks'), findsOneWidget);
    expect(find.text('Open today 10:00–14:00, 17:00–02:00'), findsOneWidget);
    await tester.tap(find.byKey(_hoursButton));
    await tester.pumpAndSettle();
    expect(find.text('24 hours'), findsOneWidget);
    expect(find.text('10:00–14:00, 17:00–02:00'), findsOneWidget);
    expect(find.text('Dec 25, 2026'), findsOneWidget);
    expect(find.text('Christmas'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('tavern_venue_hours_close_button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Christmas'), findsNothing);
  });

  testWidgets('hides special days that have passed', (tester) async {
    await pumpHours(tester, now: DateTime(2026, 12, 21, 23, 59));
    expect(find.text('Open today 24 hours'), findsOneWidget);
    await tester.tap(find.byKey(_hoursButton));
    await tester.pumpAndSettle();
    expect(find.text('Dec 20, 2026'), findsNothing);
    expect(find.text('Dec 25, 2026'), findsOneWidget);
  });

  testWidgets('speaks Slovenian, also on a special day', (tester) async {
    await pumpHours(tester, language: 'sl', now: DateTime(2026, 12, 25, 23));
    expect(find.text('Danes zaprto'), findsOneWidget);
    await tester.tap(find.byKey(_hoursButton));
    await tester.pumpAndSettle();
    expect(find.text('Petek'), findsOneWidget);
    expect(find.text('25. 12. 2026'), findsOneWidget);
    expect(find.text('Božič'), findsOneWidget);
  });

  testWidgets('follows the clock past midnight and closing time', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 18, 23, 59);
    await pumpHours(tester, clock: () => now);
    Future<void> expectAt(DateTime time, String label) async {
      now = time;
      await tester.pump(const Duration(minutes: 1));
      expect(find.text(label), findsOneWidget, reason: '$time');
    }

    await expectAt(DateTime(2026, 12, 19), 'Open until 02:00');
    await expectAt(DateTime(2026, 12, 19, 1, 59), 'Open until 02:00');
    await expectAt(DateTime(2026, 12, 19, 2), 'Closed today');
    await tester.tap(find.byKey(_hoursButton));
    await tester.pumpAndSettle();
    final saturday = tester.widget<Text>(find.text('Saturday'));
    expect(saturday.style!.fontWeight, FontWeight.bold);
  });

  testWidgets('without a normal week, shows only coming special days', (
    tester,
  ) async {
    final onlySpecial = Ok<OpeningHoursDto, ApiError>(
      _hours.copyWith(weekly: const {}),
    );
    await pumpHours(tester, result: onlySpecial);
    await tester.tap(find.text('Opening hours'));
    await tester.pumpAndSettle();
    expect(find.text('Christmas'), findsOneWidget);
    expect(find.text('Monday'), findsNothing);
    await pumpHours(tester, result: onlySpecial, now: DateTime(2026, 12, 25));
    expect(find.text('Closed today'), findsOneWidget);
    await pumpHours(tester, result: onlySpecial, now: DateTime(2026, 12, 26));
    expect(find.byKey(_hoursButton), findsNothing);
  });

  testWidgets('a special night stays until it closes, as the last one', (
    tester,
  ) async {
    final newYear = Ok<OpeningHoursDto, ApiError>(
      OpeningHoursDto(
        specialDays: [
          SpecialDayDto(
            date: DateTime.utc(2026, 12, 31),
            periods: [_period('18:00', '02:00')],
          ),
        ],
      ),
    );
    await pumpHours(tester, result: newYear, now: DateTime(2027, 1, 1, 0, 30));
    await tester.tap(find.text('Open until 02:00'));
    await tester.pumpAndSettle();
    expect(find.text('Dec 31, 2026'), findsOneWidget);
    expect(find.text('18:00–02:00'), findsOneWidget);
    await pumpHours(tester, result: newYear, now: DateTime(2027, 1, 1, 2));
    expect(find.byKey(_hoursButton), findsNothing);
  });

  testWidgets('shows nothing without hours', (tester) async {
    for (final result in [
      Ok<OpeningHoursDto, ApiError>(OpeningHoursDto()),
      Err<OpeningHoursDto, ApiError>(_offline),
    ]) {
      await pumpHours(tester, result: result);
      expect(find.byKey(_hoursButton), findsNothing);
    }
  });

  testWidgets('a logo that does not load leaves the name', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VenueTitle(
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF1B5E20,
            logoUrl: Uri.parse('https://example.com/logo.png'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern_venue_logo')), findsOneWidget);
    expect(find.text('Example Venue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide logo leaves room for the name on a small phone', (
    tester,
  ) async {
    debugNetworkImageHttpClientProvider = _LogoClient.new;
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              title: VenueTitle(
                branding: VenueBranding(
                  name: 'Example Venue',
                  primaryColorArgb: 0xFF1B5E20,
                  logoUrl: Uri.parse('https://example.com/wide.png'),
                ),
              ),
              actions: [
                TextButton(onPressed: () {}, child: const Text('Slovenščina')),
              ],
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      await precacheImage(image.image, tester.element(find.byType(Image)));
    });
    await tester.pumpAndSettle();
    debugNetworkImageHttpClientProvider = null;
    final logo = tester.getSize(
      find.byKey(const ValueKey('tavern_venue_logo')),
    );
    final name = tester.getSize(find.text('Example Venue'));
    expect(logo.width, greaterThan(20));
    expect(name.width, greaterThan(logo.width));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the gate stays neutral until the branding is known', (
    tester,
  ) async {
    final answer = Completer<ApiResult<VenueBootstrap>>();
    await tester.pumpWidget(
      VenueGate(
        repository: FakeVenueRepository(
          bootstraps: [Future.value(Err(_offline)), answer.future],
        ),
        builder: (_, bootstrap) =>
            MaterialApp(home: Text(bootstrap.branding.name)),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // A navigator would reset the address, and the app could not open a link.
    expect(find.byType(Navigator), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('We could not reach the server.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tavern_venue_retry_button')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    answer.complete(
      Ok(
        VenueBootstrap(
          branding: VenueBranding(
            name: 'Second Venue',
            primaryColorArgb: 0xFF1B5E20,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Venue'), findsOneWidget);
  });

  testWidgets('says every minute whether the venue is open', (tester) async {
    var now = DateTime(2026, 12, 18, 21, 59);
    final hours = Completer<ApiResult<OpeningHoursDto>>();
    final cubit = OpeningHoursCubit(
      FakeVenueRepository(
        openingHours: [
          Future.value(Err(_offline)),
          Future.value(Err(_offline)),
          hours.future,
        ],
      ),
    );
    addTearDown(cubit.close);
    unawaited(cubit.load());
    final said = <bool?>[];
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: OpenNowListener(
          onChecked: said.add,
          clock: () => now,
          child: const SizedBox(),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
    }
    expect(said, isEmpty);
    hours.complete(
      Ok(
        OpeningHoursDto(
          weekly: {
            Weekday.friday: [
              OpeningPeriod.parse(opens: '10:00', closes: '22:00'),
            ],
          },
        ),
      ),
    );
    await tester.pump();
    expect(said, [true]);
    now = DateTime(2026, 12, 18, 22);
    await tester.pump(const Duration(minutes: 1));
    expect(said, [true, false]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('says that nobody knows after a special night', (tester) async {
    var now = DateTime(2027, 1, 1, 3, 59);
    final cubit = OpeningHoursCubit(
      FakeVenueRepository(
        openingHours: [
          Future.value(
            Ok(
              OpeningHoursDto(
                specialDays: [
                  SpecialDayDto(
                    date: DateTime.utc(2026, 12, 31),
                    periods: [
                      OpeningPeriod.parse(opens: '18:00', closes: '04:00'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    addTearDown(cubit.close);
    await cubit.load();
    // The hours are there already, and the answer rebuilds what is around it.
    final said = <bool?>[];
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => BlocProvider.value(
          value: cubit,
          child: OpenNowListener(
            onChecked: (isOpen) => setState(() => said.add(isOpen)),
            clock: () => now,
            child: const SizedBox(),
          ),
        ),
      ),
    );
    expect(said, [true]);
    now = DateTime(2027, 1, 1, 4);
    await tester.pump(const Duration(minutes: 1));
    expect(said, [true, null]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('meets accessibility guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    for (final (size, brightness, seed) in const [
      (Size(320, 568), Brightness.light, 0xFF6B2D5C),
      (Size(1280, 800), Brightness.dark, 0xFF1B5E20),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await pumpHours(tester, brightness: brightness, seed: seed);
      await check();
      await tester.tap(find.byKey(_hoursButton));
      await tester.pumpAndSettle();
      await check();
    }
    await tester.pumpWidget(
      VenueGate(
        repository: FakeVenueRepository(
          bootstraps: [Future.value(Err(_offline))],
        ),
        builder: (_, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pumpAndSettle();
    await check();
    semantics.dispose();
  });
}
