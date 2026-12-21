import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_repository.dart';

/// What the menu screen shows.
@immutable
sealed class MenuState {
  const MenuState();
}

/// The menu is on its way.
final class MenuLoading extends MenuState {
  /// Creates a loading state.
  const MenuLoading();
}

/// The menu could not be fetched.
final class MenuFailure extends MenuState {
  /// Creates a failure caused by [error].
  const MenuFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is MenuFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The menu, without items that contain an avoided allergen.
final class MenuReady extends MenuState {
  /// Creates a ready state for [menu].
  MenuReady(this.menu, {Set<Allergen> avoided = const {}})
    : avoided = Set.unmodifiable(avoided);

  /// The full menu from the server.
  final MenuDto menu;

  /// Allergens the guest wants to avoid.
  final Set<Allergen> avoided;

  /// Categories that still have items after filtering.
  late final List<MenuCategoryDto> visibleCategories = [
    for (final category in menu.categories)
      if (category.items.where(_isAllowed).toList() case final items
          when items.isNotEmpty)
        category.copyWith(items: items),
  ];

  /// Allergens that appear on the menu, in legal order.
  late final List<Allergen> menuAllergens = [
    for (final allergen in Allergen.values)
      if (menu.categories
          .expand((category) => category.items)
          .any((item) => item.allergens.contains(allergen)))
        allergen,
  ];

  bool _isAllowed(MenuItemDto item) =>
      item.allergens.intersection(avoided).isEmpty;

  @override
  bool operator ==(Object other) =>
      other is MenuReady &&
      other.menu == menu &&
      other.avoided.length == avoided.length &&
      other.avoided.containsAll(avoided);

  @override
  int get hashCode => Object.hash(menu, Object.hashAllUnordered(avoided));
}

/// Loads the menu and filters it by allergen.
class MenuCubit extends Cubit<MenuState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  MenuCubit(this._repository) : super(const MenuLoading());

  final MenuRepository _repository;
  int _latestLoad = 0;
  Set<Allergen> _avoided = const {};

  /// Fetches the menu again, keeping the avoided allergens. If called again meanwhile, only the last call counts.
  Future<void> load() async {
    final thisLoad = ++_latestLoad;
    emit(const MenuLoading());
    final result = await _repository.fetch();
    if (isClosed || thisLoad != _latestLoad) {
      return;
    }
    emit(
      result.fold(
        onOk: (menu) => MenuReady(menu, avoided: _avoided),
        onErr: MenuFailure.new,
      ),
    );
  }

  /// Starts or stops hiding items that contain [allergen].
  void toggleAvoided(Allergen allergen) {
    if (state case MenuReady(:final menu, :final avoided)) {
      _avoided = avoided.contains(allergen)
          ? avoided.difference({allergen})
          : {...avoided, allergen};
      emit(MenuReady(menu, avoided: _avoided));
    }
  }
}
