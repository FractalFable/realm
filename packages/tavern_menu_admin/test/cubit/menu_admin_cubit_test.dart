import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_menu.dart';

void main() {
  late FakeMenuAdminRepository repository;
  late MenuAdminCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeMenuAdminRepository(sampleMenu);
    cubit = MenuAdminCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  MenuDto menu() => (cubit.state as MenuAdminReady).menu;
  bool isOnSale(String id) => menu().categories
      .expand((category) => category.items)
      .firstWhere((item) => item.id == id)
      .isAvailable;

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const MenuAdminLoading(),
        MenuAdminFailure(offline),
        const MenuAdminLoading(),
        MenuAdminReady(sampleMenu),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('shows a change, and what others changed meanwhile', () async {
    await cubit.load();
    await repository.setAvailability(const .new('lemonade', isAvailable: true));
    await cubit.change(
      (menu) => menu.moveCategory(const .new('drinks', isUp: false)),
    );
    await pumpEventQueue();
    expect(menu().categories.map((c) => c.id), ['food', 'drinks']);
    expect(isOnSale('lemonade'), isTrue);
  });

  test('no change to an item takes away what guests can choose', () async {
    final size = OptionGroupDto(
      id: 'size',
      name: LocalizedText(const {'en': 'Size'}),
      min: 1,
      max: 1,
      options: [MenuOptionDto(id: 'big', name: lager.name, price: lager.price)],
    );
    repository.menu = MenuDto(
      categories: [
        sampleMenu.categories.first.copyWith(
          items: [
            lager.copyWith(optionGroupIds: const ['size']),
          ],
        ),
      ],
      optionGroups: [size],
    );
    await cubit.load();
    await cubit.setAvailability('lager', isAvailable: false);
    await cubit.change(
      (menu) => menu.saveItem(
        SaveMenuItemRequest(
          id: 'lager',
          categoryId: 'drinks',
          name: lager.name,
          description: null,
          price: lager.price,
          allergens: const {},
        ),
      ),
    );
    await pumpEventQueue();
    final item = menu().categories.single.items.single;
    expect(item.isAvailable, isFalse);
    expect(menu().groupsOf(item), [size]);
  });

  test('shows a sold-out mark, also if the menu cannot be fetched', () async {
    await cubit.load();
    final result = cubit.setAvailability('lager', isAvailable: false);
    repository.errors.add(offline); // For the fetch after it.
    expect((await result).isOk, isTrue);
    await pumpEventQueue();
    expect(repository.errors, isEmpty);
    expect(isOnSale('lager'), isFalse);
  });

  test('after an error it fetches the menu, and keeps the last one', () async {
    await cubit.load();
    repository
      ..menu = MenuDto(categories: const [])
      ..errors.add(ApiError(code: .notFound, message: 'Gone.'));
    final result = await cubit.setAvailability('lager', isAvailable: false);
    expect(result.errorOrNull?.code, ApiErrorCode.notFound);
    await pumpEventQueue();
    expect(menu().categories, isEmpty);

    repository.errors.add(offline);
    expect(await cubit.refresh(), offline);
    expect(menu().categories, isEmpty);
  });

  test('says so when the server refuses the person', () async {
    await cubit.load();
    for (final code in [ApiErrorCode.unauthorized, ApiErrorCode.forbidden]) {
      repository.errors.add(ApiError(code: code, message: 'No.'));
      await cubit.change((menu) => menu.deleteItem('lager'));
    }
    expect(refusals, 2);
    expect(menu(), sampleMenu);
  });

  test('says so also when the person has left the section', () async {
    await cubit.load();
    final late = Completer<void>();
    repository
      ..delay = late.future
      ..errors.add(ApiError(code: .unauthorized, message: 'Ended.'));
    final change = cubit.setAvailability('lager', isAvailable: false);
    await cubit.close();
    late.complete();
    await change;
    expect(refusals, 1);
  });

  test('drops answers that come late', () async {
    await cubit.load();
    final late = Completer<void>();
    repository.delay = late.future;
    final change = cubit.setAvailability('lager', isAvailable: false);
    final refresh = cubit.refresh();
    await cubit.close();
    late.complete();
    expect((await change).isOk, isTrue);
    expect(await refresh, isNull);
    expect(isOnSale('lager'), isTrue);
  });

  test('shows a sold-out option, also if the menu cannot be fetched', () async {
    repository.menu = milkMenu;
    await cubit.load();
    final result = cubit.setOptionAvailability('oat', isAvailable: false);
    repository.errors.add(offline); // For the fetch after it.
    expect((await result).isOk, isTrue);
    await pumpEventQueue();
    expect(repository.errors, isEmpty);
    final options = menu().optionGroups.single.options;
    expect([for (final option in options) option.isAvailable], [true, false]);
  });

  test('saves a group of options, and takes a deleted one off items', () async {
    repository.menu = milkMenu;
    await repository.setOptionAvailability(
      const .new('oat', isAvailable: false),
    );
    final edited = SaveOptionGroupRequest(
      id: 'milk',
      name: lager.name,
      min: 0,
      max: 1,
      options: [
        SaveMenuOption(
          id: 'oat',
          name: oat.name,
          price: oat.price,
          allergens: const {},
        ),
      ],
    );
    await cubit.load();
    await cubit.change((menu) => menu.saveOptionGroup(edited));
    await pumpEventQueue();
    final group = menu().optionGroups.single;
    expect(group.min, 0);
    expect(group.options, [oat.withAvailability(isAvailable: false)]);

    await cubit.change((menu) => menu.deleteOptionGroup('milk'));
    await pumpEventQueue();
    expect(menu(), sampleMenu);
  });
}
