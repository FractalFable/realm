import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';
import 'pump_fiscal.dart';

void main() {
  FakeFiscalRepository fake(FiscalSetupDto setup) =>
      FakeFiscalRepository(setup: setup, menu: sampleMenu);
  Widget screen(FakeFiscalRepository repository) => BlocProvider(
    create: (_) {
      final cubit = FiscalSetupCubit(repository, onRefused: () {});
      cubit.load().ignore();
      return cubit;
    },
    child: const FiscalSetupScreen(),
  );

  testWidgets('sets the till up and turns it on after a warning', (
    tester,
  ) async {
    final repository = fake(sampleSetup(hasMethods: false));
    await pumpFiscal(tester, screen(repository), size: desktop);
    expect(tester.widget<RealmSwitchTile>(key('on')).onChanged, isNull);
    for (final (field, name) in [
      ('cash', 'Gotovina'),
      ('card', 'Kartica'),
      ('online', 'Kartica'),
    ]) {
      await tap(tester, field);
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }
    await tap(tester, 'match');
    expect(find.textContaining('Found 1'), findsOneWidget);
    await tester.scrollUntilVisible(key('item_wine'), 100);
    await tap(tester, 'item_wine');
    await tester.enterText(key('search'), 'vin');
    await tester.pumpAndSettle();
    expect(key('article_10'), findsNothing);
    expect(find.text('Vino (11)'), findsOneWidget);
    await tap(tester, 'article_12');
    await tester.scrollUntilVisible(key('on'), -100);
    await tap(tester, 'on');
    await tap(tester, 'save');
    await tap(tester, 'cancel');
    expect(repository.saved, isEmpty);
    await tap(tester, 'save');
    await tap(tester, 'confirm');
    expect(
      repository.saved.single.settings,
      FiscalSettingsDto(
        isOn: true,
        cashMethodId: '1',
        cardMethodId: '2',
        onlineMethodId: '2',
        articleIds: const {'beer': '10', 'wine': '12'},
      ),
    );
    expect(find.text('Saved'), findsOneWidget);
    expect(tester.widget<RealmButton>(key('save')).onPressed, isNull);
  });

  testWidgets('can be turned off without a warning while the till is away', (
    tester,
  ) async {
    final repository = fake(sampleSetup(isOn: true, problem: .unavailable));
    await pumpFiscal(tester, screen(repository));
    expect(key('problem'), findsOneWidget);
    await tap(tester, 'on');
    await tap(tester, 'save');
    expect(repository.saved.single.settings.isOn, isFalse);
  });

  testWidgets('works everywhere', (tester) async {
    for (final setup in [
      sampleSetup(isOn: true, articleIds: {'beer': '10', 'wine': '99'}),
      sampleSetup(problem: .credentials),
    ]) {
      await checkEverywhere(tester, () => screen(fake(setup)));
    }
    await checkEverywhere(tester, () => screen(fake(sampleSetup())), () async {
      await tester.scrollUntilVisible(key('item_beer'), 100);
      await tap(tester, 'item_beer');
    });
    await checkEverywhere(tester, () => screen(fake(sampleSetup())), () async {
      await tap(tester, 'on');
      await tap(tester, 'save');
    });
  });

  testWidgets('loads again after an error', (tester) async {
    final repository = fake(sampleSetup())
      ..errors.add(ApiError(code: .networkError, message: 'Offline'));
    await pumpFiscal(tester, screen(repository));
    expect(key('cash'), findsNothing);
    await tap(tester, 'reload');
    expect(key('cash'), findsOneWidget);
  });

  testWidgets('says why saving failed', (tester) async {
    final repository = fake(sampleSetup(isOn: true));
    await pumpFiscal(tester, screen(repository));
    repository.errors.addAll([
      for (var i = 0; i < 2; i++)
        ApiError(code: .networkError, message: 'Offline'),
    ]);
    await tap(tester, 'on');
    await tap(tester, 'save');
    expect(find.textContaining('could not reach the server'), findsOneWidget);
    expect(tester.widget<RealmButton>(key('save')).onPressed, isNotNull);
    expect(key('uncertain'), findsOneWidget);
    // It may be off now, so this can turn it on.
    await tap(tester, 'on');
    await tap(tester, 'save');
    expect(key('confirm'), findsOneWidget);
  });

  testWidgets('says that the key is missing', (tester) async {
    final repository = fake(sampleSetup());
    await pumpFiscal(tester, screen(repository));
    await tap(tester, 'on');
    await tap(tester, 'save');
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'No key',
        fieldErrors: const {'key': 'missing'},
      ),
    );
    await tap(tester, 'confirm');
    expect(find.textContaining('there is none yet'), findsOneWidget);
  });

  testWidgets('warns about ways to pay that are gone or the same', (
    tester,
  ) async {
    final setup = FiscalSetupDto(
      settings: FiscalSettingsDto(
        isOn: true,
        cashMethodId: '9',
        cardMethodId: '9',
        onlineMethodId: '8',
        articleIds: const {},
      ),
      articles: const [],
      paymentMethods: const [TillEntryDto(id: '1', name: 'Gotovina')],
    );
    await checkEverywhere(tester, () => screen(fake(setup)));
    expect(find.text('Not in the till any more'), findsNWidgets(3));
    expect(key('same_method'), findsOneWidget);
    await tap(tester, 'on');
    expect(tester.widget<RealmSwitchTile>(key('on')).onChanged, isNull);
  });

  testWidgets('says which day of the till it read last', (tester) async {
    final repository = fake(
      sampleSetup(
        problem: .unavailable,
        lastSalesDay: DateTime.utc(2026, 12, 3),
      ),
    );
    await pumpFiscal(tester, screen(repository));
    expect(find.textContaining('till: Dec 3, 2026.'), findsOneWidget);
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpFiscal(tester, screen(repository));
    expect(find.textContaining('blagajne: 3. 12. 2026.'), findsOneWidget);
  });

  testWidgets('online payments are optional, and rather not cash', (
    tester,
  ) async {
    final repository = fake(sampleSetup());
    await pumpFiscal(tester, screen(repository));
    Future<void> choose(String name) async {
      await tap(tester, 'online');
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    await choose('Gotovina');
    expect(key('online_is_cash'), findsOneWidget);
    await tap(tester, 'save');
    expect(repository.saved.last.settings.onlineMethodId, '1');
    await choose('Not chosen');
    expect(key('online_is_cash'), findsNothing);
    await tap(tester, 'save');
    expect(repository.saved.last.settings.onlineMethodId, isNull);
  });
}
