import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_menu.dart';

void main() {
  final offline = ApiError(code: .networkError, message: 'Offline.');
  final ok = Future.value(Ok<MenuDto, ApiError>(sampleMenu));

  blocTest<MenuCubit, MenuState>(
    'loads the menu',
    build: () => MenuCubit(FakeMenuRepository([ok])),
    act: (cubit) => cubit.load(),
    expect: () => [const MenuLoading(), MenuReady(sampleMenu)],
  );

  blocTest<MenuCubit, MenuState>(
    'fails, then recovers on retry',
    build: () =>
        MenuCubit(FakeMenuRepository([Future.value(Err(offline)), ok])),
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      const MenuLoading(),
      MenuFailure(offline),
      const MenuLoading(),
      MenuReady(sampleMenu),
    ],
  );

  blocTest<MenuCubit, MenuState>(
    'hides items with an avoided allergen, and shows them again',
    build: () => MenuCubit(FakeMenuRepository([ok])),
    seed: () => MenuReady(sampleMenu),
    act: (cubit) => cubit
      ..toggleAvoided(.gluten)
      ..toggleAvoided(.gluten),
    expect: () => [
      isA<MenuReady>()
          .having((s) => s.avoided, 'avoided', {Allergen.gluten})
          .having(
            (s) => s.visibleCategories.expand((c) => c.items).map((i) => i.id),
            'visible items',
            ['lemonade'],
          ),
      MenuReady(sampleMenu),
    ],
  );

  group('a refresh', () {
    final other = MenuDto(categories: [sampleMenu.categories.last]);
    final newer = Future.value(Ok<MenuDto, ApiError>(other));

    blocTest<MenuCubit, MenuState>(
      'replaces the menu without a spinner, and keeps the filter',
      build: () => MenuCubit(FakeMenuRepository([ok, newer])),
      act: (cubit) async {
        await cubit.load();
        cubit.toggleAvoided(.milk);
        await cubit.refresh();
      },
      skip: 3,
      expect: () => [
        MenuReady(other, avoided: const {.milk}),
      ],
    );

    blocTest<MenuCubit, MenuState>(
      'changes nothing if it fails, or the answer is no',
      build: () => MenuCubit(
        FakeMenuRepository([ok, Future.value(Err(offline)), newer]),
      ),
      act: (cubit) async {
        await cubit.refresh(); // There is nothing to replace yet.
        await cubit.load();
        await cubit.refresh();
        await cubit.refresh(canTake: (menu) => menu != other);
      },
      expect: () => [const MenuLoading(), MenuReady(sampleMenu)],
    );

    test('that is late does not undo a newer answer', () async {
      final late = Completer<ApiResult<MenuDto>>();
      final cubit = MenuCubit(FakeMenuRepository([ok, late.future, newer]));
      addTearDown(cubit.close);
      await cubit.load();
      final refreshing = cubit.refresh();
      await cubit.refresh(); // One at a time.
      await cubit.load();
      late.complete(Ok(sampleMenu));
      await refreshing;
      expect(cubit.state, MenuReady(other));
      await cubit.refresh(); // The next one still works.
      expect(cubit.state, MenuReady(other));
    });
  });

  test('keeps hiding the allergen after the menu is fetched again', () async {
    final cubit = MenuCubit(FakeMenuRepository([ok, ok]));
    addTearDown(cubit.close);
    await cubit.load();
    cubit.toggleAvoided(.gluten);
    await cubit.load();
    expect(cubit.state, MenuReady(sampleMenu, avoided: const {.gluten}));
  });

  test('offers only allergens on the menu, in legal order', () {
    expect(MenuReady(sampleMenu).menuAllergens, [
      Allergen.gluten,
      Allergen.milk,
    ]);
  });

  test('ignores a slow answer that a newer load replaced', () async {
    final slow = Completer<ApiResult<MenuDto>>();
    final cubit = MenuCubit(FakeMenuRepository([slow.future, ok]));
    addTearDown(cubit.close);
    final first = cubit.load();
    await cubit.load();
    slow.complete(Err(offline));
    await first;
    expect(cubit.state, MenuReady(sampleMenu));
  });

  test('does nothing when closed before the answer arrives', () async {
    final slow = Completer<ApiResult<MenuDto>>();
    final cubit = MenuCubit(FakeMenuRepository([slow.future]));
    final load = cubit.load();
    await cubit.close();
    slow.complete(ok);
    await expectLater(load, completes);
  });

  test('hides an item only if no choice avoids the allergen', () {
    bool isVisible(Set<Allergen> avoided) =>
        MenuReady(coffeeMenu, avoided: avoided).visibleCategories.isNotEmpty;
    expect(MenuReady(coffeeMenu).menuAllergens, [
      Allergen.gluten,
      Allergen.milk,
      Allergen.nuts,
    ]);
    expect(isVisible(const {.milk}), isTrue);
    expect(isVisible(const {.nuts}), isTrue);
    expect(isVisible(const {.milk, .gluten}), isFalse);
  });

  test('a sold-out option is no way around an allergen', () {
    MenuDto without(Set<String> soldOut) => coffeeMenu.copyWith(
      optionGroups: [
        for (final group in coffeeMenu.optionGroups)
          group.withOptions([
            for (final option in group.options)
              option.withAvailability(
                isAvailable: !soldOut.contains(option.id),
              ),
          ]),
      ],
    );
    bool isVisible(Set<String> soldOut) => MenuReady(
      without(soldOut),
      avoided: const {.milk},
    ).visibleCategories.isNotEmpty;
    expect(isVisible(const {'Oat'}), isFalse); // Only cow's milk is left.
    expect(isVisible(const {'Cow'}), isTrue);
    expect(isVisible(const {'Cow', 'Oat'}), isTrue); // It is sold out.
  });
}
