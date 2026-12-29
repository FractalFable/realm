import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as endpoints;

/// Reads and changes the menu. The server lets all staff mark items as sold
/// out, and only admins do the rest.
abstract interface class MenuAdminRepository {
  /// Fetches the menu as guests see it.
  Future<ApiResult<MenuDto>> fetch();

  /// Marks an item as sold out or available.
  Future<ApiResult<void>> setAvailability(SetAvailabilityRequest request);

  /// Adds or changes an item.
  Future<ApiResult<void>> saveItem(SaveMenuItemRequest request);

  /// Moves an item within its category.
  Future<ApiResult<void>> moveItem(MoveMenuEntryRequest request);

  /// Deletes an item.
  Future<ApiResult<void>> deleteItem(String id);

  /// Adds or changes a category.
  Future<ApiResult<void>> saveCategory(SaveMenuCategoryRequest request);

  /// Moves a category.
  Future<ApiResult<void>> moveCategory(MoveMenuEntryRequest request);

  /// Deletes an empty category.
  Future<ApiResult<void>> deleteCategory(String id);

  /// Marks an option as sold out or available, for every item that has it.
  Future<ApiResult<void>> setOptionAvailability(SetAvailabilityRequest request);

  /// Adds or changes a group of options.
  Future<ApiResult<void>> saveOptionGroup(SaveOptionGroupRequest request);

  /// Deletes a group of options, and takes it off every item.
  Future<ApiResult<void>> deleteOptionGroup(String id);

  /// Says what a menu from a spreadsheet would change, or imports it.
  Future<ApiResult<MenuImportResult>> importMenu(MenuImportRequest request);

  /// Fetches when things cost less.
  Future<ApiResult<HappyHoursDto>> fetchHappyHours();

  /// Adds or changes a happy hour.
  Future<ApiResult<void>> saveHappyHour(HappyHourDto happyHour);

  /// Deletes a happy hour.
  Future<ApiResult<void>> deleteHappyHour(String id);
}

/// Talks to the Tavern server.
final class ApiMenuAdminRepository implements MenuAdminRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiMenuAdminRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<MenuDto>> fetch() =>
      _api.call(getMenu, const EmptyPayload());

  @override
  Future<ApiResult<void>> setAvailability(SetAvailabilityRequest request) =>
      _api.call(setMenuItemAvailability, request);

  @override
  Future<ApiResult<void>> saveItem(SaveMenuItemRequest request) =>
      _api.call(saveMenuItem, request);

  @override
  Future<ApiResult<void>> moveItem(MoveMenuEntryRequest request) =>
      _api.call(moveMenuItem, request);

  @override
  Future<ApiResult<void>> deleteItem(String id) =>
      _api.call(deleteMenuItem, MenuEntryIdRequest(id));

  @override
  Future<ApiResult<void>> saveCategory(SaveMenuCategoryRequest request) =>
      _api.call(saveMenuCategory, request);

  @override
  Future<ApiResult<void>> moveCategory(MoveMenuEntryRequest request) =>
      _api.call(moveMenuCategory, request);

  @override
  Future<ApiResult<void>> deleteCategory(String id) =>
      _api.call(deleteMenuCategory, MenuEntryIdRequest(id));

  @override
  Future<ApiResult<void>> setOptionAvailability(
    SetAvailabilityRequest request,
  ) => _api.call(setMenuOptionAvailability, request);

  @override
  Future<ApiResult<void>> saveOptionGroup(SaveOptionGroupRequest request) =>
      _api.call(endpoints.saveOptionGroup, request);

  @override
  Future<ApiResult<void>> deleteOptionGroup(String id) =>
      _api.call(endpoints.deleteOptionGroup, MenuEntryIdRequest(id));

  @override
  Future<ApiResult<MenuImportResult>> importMenu(MenuImportRequest request) =>
      _api.call(endpoints.importMenu, request);

  @override
  Future<ApiResult<HappyHoursDto>> fetchHappyHours() =>
      _api.call(getHappyHours, const EmptyPayload());

  @override
  Future<ApiResult<void>> saveHappyHour(HappyHourDto happyHour) =>
      _api.call(endpoints.saveHappyHour, happyHour);

  @override
  Future<ApiResult<void>> deleteHappyHour(String id) =>
      _api.call(endpoints.deleteHappyHour, HappyHourIdRequest(id));
}

/// Keeps the menu in memory. For tests and previews.
///
/// It does not check what the server checks: put those errors in [errors].
final class FakeMenuAdminRepository implements MenuAdminRepository {
  /// Creates a fake with [menu].
  FakeMenuAdminRepository(this.menu);

  /// The menu as it is now.
  MenuDto menu;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// What a file would change. It is up to the server to read the file, so this
  /// does not change [menu].
  MenuImportResult importResult = const MenuImportResult();

  /// When things cost less. That does not change the prices on the [menu].
  HappyHoursDto happyHours = HappyHoursDto(isOn: true, happyHours: const []);

  /// The imports that were asked for.
  final List<MenuImportRequest> imports = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  int _added = 0;

  Future<ApiResult<T>> _answer<T>(ApiResult<T> Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? run() : Err(error);
  }

  Future<ApiResult<void>> _change(
    List<MenuCategoryDto> Function(List<MenuCategoryDto> categories) change,
  ) => _answer(() {
    menu = menu.copyWith(categories: change([...menu.categories]));
    return const Ok(null);
  });

  Future<ApiResult<void>> _changeItems(
    List<MenuItemDto> Function(MenuCategoryDto category) change,
  ) => _change(
    (categories) => [
      for (final category in categories)
        category.copyWith(items: change(category)),
    ],
  );

  static List<T> _moved<T>(List<T> entries, int from, {required bool isUp}) {
    final to = from + (isUp ? -1 : 1);
    return from < 0 || to < 0 || to >= entries.length
        ? entries
        : ([...entries]
            ..removeAt(from)
            ..insert(to, entries[from]));
  }

  @override
  Future<ApiResult<MenuDto>> fetch() => _answer(() => Ok(menu));

  @override
  Future<ApiResult<HappyHoursDto>> fetchHappyHours() =>
      _answer(() => Ok(happyHours));

  @override
  Future<ApiResult<void>> saveHappyHour(HappyHourDto happyHour) => _answer(() {
    final HappyHourDto(:id, :days, :hours, :percentOff, :categoryIds) =
        happyHour;
    final saved = HappyHourDto(
      id: id ?? 'new-${++_added}',
      days: days,
      hours: hours,
      percentOff: percentOff,
      categoryIds: categoryIds,
    );
    happyHours = HappyHoursDto(
      isOn: happyHours.isOn,
      happyHours: [
        for (final other in happyHours.happyHours)
          if (other.id == id) saved else other,
        if (id == null) saved,
      ],
    );
    return const Ok(null);
  });

  @override
  Future<ApiResult<void>> deleteHappyHour(String id) => _answer(() {
    happyHours = HappyHoursDto(
      isOn: happyHours.isOn,
      happyHours: [
        for (final other in happyHours.happyHours)
          if (other.id != id) other,
      ],
    );
    return const Ok(null);
  });

  @override
  Future<ApiResult<MenuImportResult>> importMenu(MenuImportRequest request) {
    imports.add(request);
    return _answer(
      () => Ok(
        request.accepted == importResult
            ? importResult.copyWith(isDone: true)
            : importResult,
      ),
    );
  }

  @override
  Future<ApiResult<void>> setAvailability(SetAvailabilityRequest request) =>
      _changeItems(
        (category) => [
          for (final item in category.items)
            if (item.id == request.id)
              item.copyWith(isAvailable: request.isAvailable)
            else
              item,
        ],
      );

  @override
  Future<ApiResult<void>> saveItem(SaveMenuItemRequest request) {
    final old = menu.categories
        .expand((category) => category.items)
        .where((item) => item.id == request.id)
        .firstOrNull;
    final saved = MenuItemDto(
      id: request.id ?? 'new-${++_added}',
      name: request.name,
      description: request.description,
      price: request.price,
      allergens: request.allergens,
      isAvailable: old?.isAvailable ?? true,
      optionGroupIds: request.optionGroupIds ?? old?.optionGroupIds ?? const [],
    );
    return _changeItems((category) {
      final isHere = category.id == request.categoryId;
      final wasHere = category.items.contains(old);
      return [
        for (final item in category.items)
          if (item.id != saved.id) item else if (isHere) saved,
        if (isHere && !wasHere) saved,
      ];
    });
  }

  @override
  Future<ApiResult<void>> moveItem(MoveMenuEntryRequest request) =>
      _changeItems(
        (category) => _moved(
          category.items,
          category.items.indexWhere((item) => item.id == request.id),
          isUp: request.isUp,
        ),
      );

  @override
  Future<ApiResult<void>> deleteItem(String id) => _changeItems(
    (category) => [
      for (final item in category.items)
        if (item.id != id) item,
    ],
  );

  @override
  Future<ApiResult<void>> saveCategory(SaveMenuCategoryRequest request) =>
      _change(
        (categories) => [
          for (final category in categories)
            if (category.id == request.id)
              category.copyWith(
                name: request.name,
                station: request.station,
                hours: request.hours,
              )
            else
              category,
          if (request.id == null)
            MenuCategoryDto(
              id: 'new-${++_added}',
              name: request.name,
              station: request.station ?? .bar,
              items: const [],
              hours: request.hours ?? const [],
            ),
        ],
      );

  @override
  Future<ApiResult<void>> moveCategory(MoveMenuEntryRequest request) => _change(
    (categories) => _moved(
      categories,
      categories.indexWhere((category) => category.id == request.id),
      isUp: request.isUp,
    ),
  );

  @override
  Future<ApiResult<void>> deleteCategory(String id) => _change(
    (categories) => categories..removeWhere((category) => category.id == id),
  );

  @override
  Future<ApiResult<void>> setOptionAvailability(
    SetAvailabilityRequest request,
  ) => _answer(() {
    menu = menu.withOptionAvailability(
      request.id,
      isAvailable: request.isAvailable,
    );
    return const Ok(null);
  });

  @override
  Future<ApiResult<void>> saveOptionGroup(SaveOptionGroupRequest request) =>
      _answer(() {
        final old = menu.optionGroups
            .where((group) => group.id == request.id)
            .firstOrNull;
        final saved = OptionGroupDto(
          id: request.id ?? 'new-${++_added}',
          name: request.name,
          min: request.min,
          max: request.max,
          options: [
            for (final option in request.options)
              MenuOptionDto(
                id: option.id ?? 'new-${++_added}',
                name: option.name,
                price: option.price,
                allergens: option.allergens,
                isAvailable:
                    old?.options
                        .where((other) => other.id == option.id)
                        .firstOrNull
                        ?.isAvailable ??
                    true,
              ),
          ],
        );
        menu = menu.copyWith(
          optionGroups: [
            for (final group in menu.optionGroups)
              if (group.id == saved.id) saved else group,
            if (old == null) saved,
          ],
        );
        return const Ok(null);
      });

  @override
  Future<ApiResult<void>> deleteOptionGroup(String id) => _answer(() {
    menu = menu.copyWith(
      categories: [
        for (final category in menu.categories)
          category.copyWith(
            items: [
              for (final item in category.items)
                item.copyWith(
                  optionGroupIds: [
                    for (final groupId in item.optionGroupIds)
                      if (groupId != id) groupId,
                  ],
                ),
            ],
          ),
      ],
      optionGroups: [
        for (final group in menu.optionGroups)
          if (group.id != id) group,
      ],
    );
    return const Ok(null);
  });
}

/// How a sold-out mark changes a menu.
extension OptionAvailability on MenuDto {
  /// Copies this menu with the option [id] sold out or not.
  MenuDto withOptionAvailability(String id, {required bool isAvailable}) =>
      copyWith(
        optionGroups: [
          for (final group in optionGroups)
            group.withOptions([
              for (final option in group.options)
                if (option.id == id)
                  option.withAvailability(isAvailable: isAvailable)
                else
                  option,
            ]),
        ],
      );
}
