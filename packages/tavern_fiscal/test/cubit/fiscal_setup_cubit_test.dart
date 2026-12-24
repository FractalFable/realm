import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeFiscalRepository repository;
  late FiscalSetupCubit cubit;
  late int refusals;
  Future<void> load({FakeFiscalRepository? from}) async {
    repository =
        from ?? FakeFiscalRepository(setup: sampleSetup(), menu: sampleMenu);
    refusals = 0;
    cubit = FiscalSetupCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
    await cubit.load();
  }

  FiscalSetupReady ready() => cubit.state as FiscalSetupReady;
  List<String> missing() => [for (final i in ready().withoutArticle) i.id];

  test('matches items by name, and leaves doubts to the admin', () async {
    await load();
    expect(missing(), ['beer', 'wine', 'soup']);
    expect(cubit.matchByName(), 1);
    expect(ready().draft.articleIds, {'beer': '10'});
    expect(ready().isChanged, isTrue);
    expect(cubit.matchByName(), 0);
  });

  test('matching keeps what the admin has chosen', () async {
    await load();
    cubit
      ..setArticle('beer', '13')
      ..matchByName();
    expect(ready().draft.articleIds, {'beer': '13'});
    cubit.setArticle('beer', null);
    expect(ready().draft.articleIds, isEmpty);
    expect(ready().isChanged, isFalse);
  });

  test(
    'knows when an article is gone, but only if the till is there',
    () async {
      final articleIds = {'beer': '10', 'wine': '99', 'soup': '13'};
      await load(
        from: FakeFiscalRepository(
          setup: sampleSetup(articleIds: articleIds),
          menu: sampleMenu,
        ),
      );
      expect(missing(), ['wine']);
      await load(
        from: FakeFiscalRepository(
          setup: sampleSetup(articleIds: articleIds, problem: .unavailable),
          menu: sampleMenu,
        ),
      );
      expect(missing(), isEmpty);
    },
  );

  test('cannot be on before it knows cash and card', () async {
    await load(
      from: FakeFiscalRepository(
        setup: sampleSetup(hasMethods: false),
        menu: sampleMenu,
      ),
    );
    cubit.setOn(isOn: true);
    expect(ready().draft.isOn, isFalse);
    cubit
      ..setCash('1')
      ..setOn(isOn: true);
    expect(ready().draft.isOn, isFalse);
    cubit
      ..setCard('2')
      ..setOn(isOn: true);
    expect(ready().draft.isOn, isTrue);
  });

  test('saves once, and takes no changes meanwhile', () async {
    await load();
    cubit.setArticle('beer', '10');
    final gate = Completer<void>();
    repository.delay = gate.future;
    final first = cubit.save();
    expect(await cubit.save(), isNull);
    cubit.setArticle('beer', null);
    gate.complete();
    expect(await first, isNull);
    expect(repository.saved.single.settings.articleIds, {'beer': '10'});
    expect(ready().isChanged, isFalse);
  });

  test('keeps the changes when saving fails', () async {
    await load();
    cubit.setArticle('beer', '10');
    final refused = ApiError(code: .forbidden, message: 'Confirm first');
    repository.errors.add(refused);
    expect(await cubit.save(), refused);
    expect(ready().isChanged, isTrue);
    expect(ready().isBusy, isFalse);
    expect(refusals, 1);
  });

  final offline = ApiError(code: .networkError, message: 'Offline');

  for (final wasOn in [false, true]) {
    final direction = wasOn ? 'off' : 'on';
    test('an answer that got lost while turning it $direction', () async {
      final before = sampleSetup(isOn: wasOn);
      final after = sampleSetup(isOn: !wasOn);
      await load(
        from: FakeFiscalRepository(setup: before, menu: sampleMenu),
      );
      // The server is away, so nobody knows what it has.
      cubit.setOn(isOn: !wasOn);
      repository.errors.addAll([offline, offline]);
      expect(await cubit.save(), offline);
      expect(ready().isUncertain, isTrue);
      // It has saved it. Going back must not look like it was never sent.
      repository.currentSetup = after;
      cubit.setOn(isOn: wasOn);
      expect(ready().isChanged, isTrue);
      expect(ready().turnsOn, wasOn);
      repository.errors.add(
        ApiError(
          code: .conflict,
          message: 'Changed',
          fieldErrors: const {'settings': 'changed'},
        ),
      );
      final error = await cubit.save();
      expect(error?.fieldErrors, {'settings': 'changed'});
      expect(ready().setup, after);
      expect(ready().draft, after.settings);
      expect(ready().isUncertain, isFalse);
    });
  }

  test('a slow server may save it after all', () async {
    await load();
    cubit.setOn(isOn: true);
    repository.errors.add(offline);
    expect(await cubit.save(), offline);
    expect(ready().setup.settings.isOn, isFalse);
    cubit.setOn(isOn: false);
    expect(ready().isChanged, isTrue);
    expect(await cubit.save(), isNull);
    expect(ready().isChanged, isFalse);
  });

  test('finds out by itself that it was saved after all', () async {
    await load();
    cubit.setOn(isOn: true);
    repository
      ..errors.add(offline)
      ..currentSetup = sampleSetup(isOn: true);
    expect(await cubit.save(), isNull);
    expect(ready().isChanged, isFalse);
    expect(ready().setup.settings.isOn, isTrue);
  });

  test('says what it has seen before, so that the server can check', () async {
    await load();
    cubit.setOn(isOn: true);
    await cubit.save();
    expect(repository.saved.single.before, sampleSetup().settings);
  });

  test('asking the till again keeps the changes', () async {
    await load(
      from: FakeFiscalRepository(
        setup: sampleSetup(isOn: true, problem: .unavailable),
        menu: sampleMenu,
      ),
    );
    cubit.setOn(isOn: false);
    repository.currentSetup = sampleSetup(isOn: true);
    expect(await cubit.askAgain(), isNull);
    expect(ready().setup.problem, isNull);
    expect(ready().draft.isOn, isFalse);
    // Unless somebody else has changed the same.
    repository.currentSetup = sampleSetup(articleIds: {'beer': '10'});
    final error = await cubit.askAgain();
    expect(error?.fieldErrors, {'settings': 'changed'});
    expect(ready().draft.articleIds, {'beer': '10'});
  });

  test('a way to pay that is gone does not count', () async {
    final gone = FiscalSetupDto(
      settings: sampleSetup().settings,
      articles: const [],
      paymentMethods: const [TillEntryDto(id: '1', name: 'Gotovina')],
    );
    await load(
      from: FakeFiscalRepository(setup: gone, menu: sampleMenu),
    );
    cubit.setOn(isOn: true);
    expect(ready().draft.isOn, isFalse);
  });

  test('says why it cannot load, and loads again', () async {
    await load(
      from: FakeFiscalRepository(setup: sampleSetup(), menu: sampleMenu)
        ..errors.add(offline),
    );
    expect(cubit.state, FiscalSetupFailure(offline));
    await cubit.load();
    expect(ready().menu, sampleMenu);
  });
}
