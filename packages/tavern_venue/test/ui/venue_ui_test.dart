import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_venue/tavern_venue.dart';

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

  testWidgets('meets accessibility guidelines, light and dark', (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    Future<void> check() async {
      await tester.pumpAndSettle();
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
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      final branding = VenueBranding(
        name: 'Example Venue with a rather long name',
        primaryColorArgb: seed,
        tagline: 'Good food and drinks',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRealmTheme(branding, brightness: brightness),
          home: Scaffold(
            appBar: AppBar(title: VenueTitle(branding: branding)),
          ),
        ),
      );
      await check();
      await tester.pumpWidget(
        VenueGate(
          repository: FakeVenueRepository(
            bootstraps: [Future.value(Err(_offline))],
          ),
          builder: (_, _) => const SizedBox.shrink(),
        ),
      );
      await check();
      await tester.pumpWidget(const SizedBox.shrink());
    }
    semantics.dispose();
  });
}
