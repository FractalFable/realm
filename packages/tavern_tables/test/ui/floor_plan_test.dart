import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_tables/tavern_tables.dart';

import '../sample_tables.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_tables_$name'));

const _phone = Size(390, 844);

void main() {
  late FakeTableRepository repository;
  setUp(
    () => repository = FakeTableRepository([
      sampleTable('1', spot: const TableSpot(x: 1, y: 1)),
      sampleTable('2'),
      sampleTable('3', zone: 'Terrace'),
    ]),
  );
  TableSpot? spot(int index) => repository.tables[index].spot;

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = _phone,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = TablesCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: TablesScreen(
              venueName: 'Example Venue',
              link: (_) => Uri.parse('https://example.com'),
              onPrint: (_) => true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = _phone,
  }) async {
    await pump(tester, brightness: brightness, seed: seed, size: size);
    await tap(tester, 'plan_button');
  }

  bool canSave(WidgetTester tester) =>
      tester.widget<RealmButton>(_key('plan_save_button')).onPressed != null;

  testWidgets('a finger drags a table on a phone, cell by cell', (
    tester,
  ) async {
    await open(tester);
    expect(canSave(tester), isFalse);
    // 24 pixels are a cell. Neither the page nor the plan may scroll instead.
    await tester.drag(_key('spot_t1'), const Offset(50, 100));
    await tester.pumpAndSettle();
    await tap(tester, 'plan_save_button');
    expect(_key('plan_dialog'), findsNothing);
    expect(spot(0), const TableSpot(x: 3, y: 5));
  });

  testWidgets('places, moves and shapes a table without dragging', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'plan_place_t2');
    for (final button in [
      ...['right', 'down', 'down', 'left', 'up'],
      ...['wider', 'wider', 'narrower', 'longer', 'shorter', 'shorter'],
      'round',
    ]) {
      await tap(tester, 'plan_$button');
    }
    // It cannot get any smaller.
    expect(
      tester.widget<RealmIconButton>(_key('plan_shorter')).onPressed,
      isNull,
    );
    await tap(tester, 'plan_zone_1');
    expect(_key('spot_t2'), findsNothing);
    await tap(tester, 'plan_place_t3');
    await tap(tester, 'plan_save_button');
    expect(
      spot(1),
      const TableSpot(x: 5, y: 2, width: 4, height: 2, shape: .round),
    );
    expect(spot(2), const TableSpot(x: 1, y: 1));
  });

  testWidgets('takes a table off the plan', (tester) async {
    await open(tester);
    await tap(tester, 'spot_t1');
    await tap(tester, 'plan_remove');
    expect(_key('plan_place_t1'), findsOneWidget);
    await tap(tester, 'plan_save_button');
    expect(spot(0), isNull);
  });

  testWidgets('asks before it drops changes, but not without any', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'plan_close_button');
    expect(_key('plan_dialog'), findsNothing);

    await tap(tester, 'plan_button');
    await tap(tester, 'plan_place_t2');
    await tap(tester, 'plan_close_button');
    await tap(tester, 'cancel_button');
    expect(_key('spot_t2'), findsOneWidget);
    await tap(tester, 'plan_close_button');
    await tap(tester, 'confirm_button');
    expect(_key('plan_dialog'), findsNothing);
    expect(spot(1), isNull);
  });

  testWidgets('stays open until it is saved', (tester) async {
    await open(tester);
    await tap(tester, 'plan_place_t2');
    await tap(tester, 'spot_t2'); // The keys move it now.
    repository.errors.add(offline);
    await tap(tester, 'plan_save_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    // The server may have saved it, so going back is a change too.
    await tap(tester, 'plan_remove');
    expect(canSave(tester), isTrue);
    await tap(tester, 'plan_place_t2');
    await tap(tester, 'spot_t2');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('plan_save_button'));
    await tester.pump();
    expect(canSave(tester), isFalse);
    final sent = tester.getRect(_key('spot_t2'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(_key('spot_t2')), sent);
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('plan_dialog'), findsNothing);
    expect(spot(1), isNotNull);
  });

  testWidgets('a venue without tables has no plan yet', (tester) async {
    repository.tables = const [];
    await pump(tester);
    expect(_key('plan_button'), findsNothing);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await open(tester);
    expect(find.text('Še ni na tlorisu'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, _phone),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
    (Brightness.light, 0xFF1B5E20, Size(1000, 400)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await open(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tap(tester, 'plan_place_t2');
      await check();
      await tester.ensureVisible(_key('plan_remove'));
      await tester.pumpAndSettle();
      await check();
      semantics.dispose();
    });
  }
}
