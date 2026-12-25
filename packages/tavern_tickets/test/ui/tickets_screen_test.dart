import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_tickets/tavern_tickets.dart';

import '../sample.dart';

void main() {
  late FakeTicketRepository repository;
  Finder key(String name) => find.byKey(ValueKey('tavern_tickets_$name'));

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    ValueChanged<bool>? onSoundChanged,
    ValueChanged<TicketLineDto>? onOpenRecipe,
  }) async {
    final cubit = TicketsCubit(
      repository,
      station: .kitchen,
      onNewTicket: () {},
      onRefused: () {},
    )..start();
    repository.say(const LiveConnected());
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildRealmTheme(
          VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider(
            create: (_) => cubit,
            child: TicketsScreen(
              isSoundOn: true,
              onSoundChanged: onSoundChanged ?? (_) {},
              onOpenRecipe: onOpenRecipe ?? (_) {},
              clock: () => noon,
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
    repository = FakeTicketRepository([
      sampleTicket(1, minutesAgo: 61),
      sampleTicket(2, note: 'No onion'),
      sampleTicket(3, station: .bar),
    ]);
  });

  testWidgets('says who collects an order', (tester) async {
    repository = FakeTicketRepository([sampleTicket(4, pickupName: 'Eva')]);
    await pump(tester);
    expect(find.text('Takeaway: Eva'), findsOneWidget);
  });

  testWidgets('shows the longest wait first, until all is made', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Kitchen (2)'), findsOneWidget);
    expect(find.text('Table 2, Terrace'), findsOneWidget);
    expect(find.text('Table 3, Terrace'), findsNothing);
    expect(find.text('No onion'), findsOneWidget);
    expect(find.text('1 h 1 min'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);
    expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    expect(
      tester.getTopLeft(key('order_o1')).dx,
      lessThan(tester.getTopLeft(key('order_o2')).dx),
    );
    await tap(tester, 'done_1');
    expect(find.text('Kitchen (1)'), findsOneWidget);
    await tap(tester, 'done_2');
    expect(find.textContaining('Nothing to make'), findsOneWidget);
    expect(repository.tickets.single.number, 3);
  });

  testWidgets('says how the guest wants it, with a recipe and without', (
    tester,
  ) async {
    repository = FakeTicketRepository([
      sampleTicket(1, options: sampleOptions),
      sampleTicket(2, options: sampleOptions, hasRecipe: true),
    ]);
    await pump(tester);
    expect(find.text('+ Extra bread'), findsNWidgets(2));
    expect(find.text('+ Cream'), findsNWidgets(2));
  });

  testWidgets('says when an order was cancelled, or the server is gone', (
    tester,
  ) async {
    await pump(tester);
    expect(key('connection'), findsNothing);
    repository.errors.add(ApiError(code: .conflict, message: 'Too late.'));
    await tap(tester, 'done_2');
    expect(
      find.text('Order 2: It was cancelled, or is ready already.'),
      findsOneWidget,
    );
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
    expect(find.text('Kuhinja (2)'), findsOneWidget);
    expect(find.text('2 × Juha dneva'), findsNWidgets(2));
  });

  testWidgets('cannot be done twice while the first is on its way', (
    tester,
  ) async {
    await pump(tester);
    final gate = Completer<void>();
    repository.delay = gate.future;
    await tester.tap(key('done_2'));
    await tester.pump();
    VoidCallback? press(int number) =>
        tester.widget<FilledButton>(key('done_$number')).onPressed;
    expect((press(2), press(1) == null), (null, false));
    gate.complete();
    await tester.pumpAndSettle();
    expect(key('done_2'), findsNothing);
  });

  testWidgets('a ticket stands out from 15 minutes on', (tester) async {
    for (final (minutes, icons) in [(14, 0), (15, 1)]) {
      repository.tickets = [sampleTicket(1, minutesAgo: minutes)];
      await pump(tester);
      expect(find.byIcon(Icons.timer_outlined), findsNWidgets(icons));
    }
  });

  testWidgets('fills the width with cards that are wide enough', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repository.tickets = [for (var i = 1; i <= 5; i++) sampleTicket(i)];
    for (final (width, columns) in [(390.0, 1), (900.0, 2), (924.0, 3)]) {
      await tester.binding.setSurfaceSize(Size(width, 2000));
      await pump(tester);
      final rects = [
        for (var i = 1; i <= 5; i++) tester.getRect(key('order_o$i')),
      ];
      expect(rects.where((r) => r.top == rects.first.top), hasLength(columns));
      expect(rects.every((r) => r.width >= 300), isTrue);
    }
  });

  testWidgets('turns the sound off', (tester) async {
    bool? isOn;
    await pump(tester, onSoundChanged: (value) => isOn = value);
    await tap(tester, 'sound_button');
    expect(isOn, isFalse);
  });

  testWidgets('only a line with a recipe opens it', (tester) async {
    repository.tickets = [sampleTicket(1), sampleTicket(2, hasRecipe: true)];
    final opened = <String>[];
    await pump(tester, onOpenRecipe: (line) => opened.add(line.itemId));
    expect(key('recipe_1_0'), findsNothing);
    await tap(tester, 'recipe_2_0');
    expect(opened, ['soup']);
    expect(find.text('Kitchen (2)'), findsOneWidget);
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    repository.tickets = [
      ...repository.tickets,
      sampleTicket(4, hasRecipe: true),
    ];
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await tester.binding.setSurfaceSize(size);
      for (final brightness in Brightness.values) {
        for (final seed in [0xFF6B2D5C, 0xFFFFC107]) {
          await pump(tester, brightness: brightness, seed: seed);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
      }
    }
    semantics.dispose();
  });
}
