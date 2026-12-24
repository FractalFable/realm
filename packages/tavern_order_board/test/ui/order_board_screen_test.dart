import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/tavern_order_board.dart';

import '../sample.dart';

void main() {
  late FakeOrderBoardRepository repository;
  Finder key(String name) => find.byKey(ValueKey('tavern_board_$name'));

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    ValueChanged<bool>? onSoundChanged,
  }) async {
    final cubit = OrderBoardCubit(
      repository,
      onNewOrder: () {},
      onRefused: () {},
    )..start();
    repository.say(const LiveConnected());
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildRealmTheme(
          VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider(
            create: (_) => cubit,
            child: OrderBoardScreen(
              isSoundOn: true,
              onSoundChanged: onSoundChanged ?? (_) {},
              clock: () => noon.add(const Duration(minutes: 5)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  setUp(() {
    repository = FakeOrderBoardRepository([
      sampleOrder(1, status: .ready),
      sampleOrder(2, note: 'No ice'),
    ]);
  });

  testWidgets('moves orders on until they are gone', (tester) async {
    await pump(tester);
    expect(find.text('Table 2, Terrace'), findsOneWidget);
    expect(find.text('Order 2, 5 min ago'), findsOneWidget);
    expect(find.text('No ice'), findsOneWidget);
    expect(find.text('New (1)'), findsOneWidget);
    expect(find.text('In progress (0)'), findsNothing); // On a phone.
    await tap(tester, 'next_2');
    expect(find.text('In progress (1)'), findsOneWidget);
    await tap(tester, 'next_2');
    expect(find.text('Ready (2)'), findsOneWidget);
    await tap(tester, 'next_2');
    await tap(tester, 'next_1');
    expect(find.textContaining('No open orders'), findsOneWidget);
  });

  testWidgets('can skip to served, and cancels only after a question', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'more_2');
    await tap(tester, 'cancel_item');
    await tap(tester, 'keep_button');
    expect(repository.orders, hasLength(2));
    await tap(tester, 'more_2');
    await tap(tester, 'cancel_item');
    await tap(tester, 'cancel_button');
    expect(repository.orders.single.number, 1);
    await tap(tester, 'more_1');
    expect(key('serve_item'), findsNothing); // It is the next step anyway.
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    repository
      ..orders = [sampleOrder(3)]
      ..sayChanged();
    await tester.pumpAndSettle();
    await tap(tester, 'more_3');
    await tap(tester, 'serve_item');
    expect(repository.orders, isEmpty);
  });

  testWidgets('says when a colleague was faster, or the server is gone', (
    tester,
  ) async {
    await pump(tester);
    expect(key('connection'), findsNothing);
    repository.errors.add(ApiError(code: .conflict, message: 'Too late.'));
    await tap(tester, 'next_2');
    expect(
      find.text('Order 2: Someone else has already moved this order on.'),
      findsOneWidget,
    );
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Paid.',
        fieldErrors: const {'payments': 'paid'},
      ),
    );
    await tap(tester, 'next_2');
    expect(find.textContaining('already paid for this order'), findsOneWidget);
    repository.say(const LiveLost());
    await tester.pumpAndSettle();
    expect(find.textContaining('No live connection'), findsOneWidget);
    repository.errors.add(offline);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(find.textContaining('may be out of date'), findsOneWidget);
    expect(find.text('Table 2, Terrace'), findsOneWidget);
  });

  testWidgets('tries again after it could not load, in Slovenian', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.errors.addAll([offline, offline]);
    await pump(tester);
    expect(find.textContaining('Strežnik ni dosegljiv'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('2 × Hišno pivo'), findsNWidgets(2));
    expect(find.text('Miza 2, Terrace'), findsOneWidget);
  });

  testWidgets('turns the sound off', (tester) async {
    bool? isOn;
    await pump(tester, onSoundChanged: (value) => isOn = value);
    await tap(tester, 'sound_button');
    expect(isOn, isFalse);
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await tester.binding.setSurfaceSize(size);
      for (final brightness in Brightness.values) {
        await pump(tester, brightness: brightness);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
    expect(find.text('In progress (0)'), findsOneWidget); // On a tablet.
    semantics.dispose();
  });
}
