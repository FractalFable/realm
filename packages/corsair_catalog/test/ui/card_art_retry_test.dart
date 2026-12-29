import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

/// A server whose answers the test chooses. It counts what it was asked for.
class _Server extends Fake implements HttpClient {
  int status = HttpStatus.ok;
  int asked = 0;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    asked++;
    return _Request(status);
  }
}

class _Request(final int status) extends Fake implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _Response(status);
}

class _Response(@override final int statusCode)
    extends Fake
    implements HttpClientResponse {
  Stream<List<int>> get _body =>
      Stream.value(statusCode == HttpStatus.ok ? _png : const []);

  @override
  int get contentLength => -1;

  @override
  HttpClientResponseCompressionState get compressionState => .notCompressed;

  @override
  Future<E> drain<E>([E? futureValue]) => _body.drain(futureValue);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _body.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

void main() {
  final card = CardDefinition(
    id: 'TP01-001',
    name: 'Aurelia Vanguard',
    type: .leader,
    colors: const {.red},
    life: 4,
    power: 5000,
    imagePath: 'one.png',
  );
  final catalog = CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'test-pack',
      name: 'Test Pack',
      version: '1.0.0',
      imageBaseUrl: Uri.parse('https://example.com/cards/'),
      cards: [card],
    ),
  );
  const fallback = Key('fallback');
  late _Server server;

  setUp(() {
    server = _Server();
    debugNetworkImageHttpClientProvider = () => server;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<void> show(WidgetTester tester, {int copies = 1}) => tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: Column(
        children: [
          for (var i = 0; i < copies; i++)
            Expanded(
              child: CorsairCardArt(
                card: card,
                catalog: catalog,
                fallback: const SizedBox(key: fallback),
              ),
            ),
        ],
      ),
    ),
  );

  /// Lets the answer and the picture in it arrive, which takes real time.
  Future<void> arrive(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  testWidgets('a picture that failed comes when the server is back', (
    tester,
  ) async {
    server.status = HttpStatus.badGateway;
    await show(tester, copies: 2);
    await arrive(tester);
    expect(find.byKey(fallback), findsNWidgets(2));
    expect(server.asked, 1);

    await tester.pump(const Duration(seconds: 1));
    await arrive(tester);
    expect(find.byKey(fallback), findsNWidgets(2));
    expect(server.asked, 2);

    server.status = HttpStatus.ok;
    await tester.pump(const Duration(seconds: 3));
    await arrive(tester);
    expect(find.byKey(fallback), findsNothing);
    expect(server.asked, 3);
    debugNetworkImageHttpClientProvider = null;
  });

  testWidgets('it asks a few times, and again for the card in a new place', (
    tester,
  ) async {
    server.status = HttpStatus.badGateway;
    await show(tester);
    await arrive(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(minutes: 2));
      await arrive(tester);
    }
    expect(server.asked, 6);

    await tester.pumpWidget(const SizedBox());
    server.status = HttpStatus.ok;
    await show(tester);
    await arrive(tester);
    expect(find.byKey(fallback), findsNothing);
    debugNetworkImageHttpClientProvider = null;
  });

  testWidgets('it does not ask again for a picture that is not there', (
    tester,
  ) async {
    server.status = HttpStatus.notFound;
    await show(tester);
    await arrive(tester);
    await tester.pump(const Duration(minutes: 2));
    await arrive(tester);
    expect(find.byKey(fallback), findsOneWidget);
    expect(server.asked, 1);
    debugNetworkImageHttpClientProvider = null;
  });
}
