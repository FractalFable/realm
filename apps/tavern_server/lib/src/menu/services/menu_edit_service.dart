import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_edit_repository.dart';
import 'menu_import_plan.dart';

/// Checks what staff enter before it goes on the menu. The account `by` is who
/// enters it.
class MenuEditService(final MenuEditRepository _menu) {
  /// Marks an item as sold out or available.
  Future<ApiResult<void>> setAvailability(
    SetAvailabilityRequest request, {
    required String by,
  }) => _ifId(
    request.id,
    () => _menu.setAvailability(request.id, value: request.isAvailable, by: by),
  );

  /// Adds or changes an item.
  Future<ApiResult<void>> saveItem(
    SaveMenuItemRequest request, {
    required String by,
  }) async {
    final description = request.description;
    final errors = {
      if (!isMenuName(request.name)) 'name': 'invalid',
      if (description != null && !isMenuDescription(description))
        'description': 'invalid',
      if (!isMenuPrice(request.price.minorUnits)) 'price': 'invalid',
      if (request.optionGroupIds case final ids?
          when ids.length > maxOptionGroupsPerItem ||
              ids.toSet().length != ids.length ||
              ids.any(_isImpossible))
        'optionGroupIds': 'invalid',
    };
    return errors.isEmpty
        ? await _ifId(
            request.categoryId,
            () => _ifId(request.id, () => _menu.saveItem(request, by: by)),
          )
        : Err(_invalid(errors));
  }

  /// Moves an item within its category.
  Future<ApiResult<void>> moveItem(MoveMenuEntryRequest request) =>
      _ifId(request.id, () => _menu.moveItem(request.id, isUp: request.isUp));

  /// Deletes an item.
  Future<ApiResult<void>> deleteItem(String id, {required String by}) =>
      _ifId(id, () => _menu.deleteItem(id, by: by));

  /// Adds or changes a category. It can have hours only if the venue
  /// [hasClock], because nobody else could say when they are.
  Future<ApiResult<void>> saveCategory(
    SaveMenuCategoryRequest request, {
    required String by,
    required bool hasClock,
  }) async {
    final hours = request.hours ?? const [];
    final errors = {
      if (!isMenuName(request.name)) 'name': 'invalid',
      if (hours.length > maxServingHours)
        'hours': 'tooMany'
      else if (hours.isNotEmpty && !hasClock)
        'hours': 'timeZone',
    };
    return errors.isEmpty
        ? await _ifId(request.id, () => _menu.saveCategory(request, by: by))
        : Err(_invalid(errors));
  }

  /// Moves a category.
  Future<ApiResult<void>> moveCategory(MoveMenuEntryRequest request) => _ifId(
    request.id,
    () => _menu.moveCategory(request.id, isUp: request.isUp),
  );

  /// Deletes an empty category.
  Future<ApiResult<void>> deleteCategory(String id, {required String by}) =>
      _ifId(id, () => _menu.deleteCategory(id, by: by));

  /// Marks an option as sold out or available.
  Future<ApiResult<void>> setOptionAvailability(
    SetAvailabilityRequest request, {
    required String by,
  }) => _ifId(
    request.id,
    () => _menu.setOptionAvailability(
      request.id,
      value: request.isAvailable,
      by: by,
    ),
  );

  /// Adds or changes a group of options.
  Future<ApiResult<void>> saveOptionGroup(
    SaveOptionGroupRequest request, {
    required String by,
  }) async {
    final SaveOptionGroupRequest(:name, :min, :max, :options) = request;
    final ids = [for (final option in options) ?option.id];
    final currencies = {
      for (final option in options) option.price.currencyCode,
    };
    final errors = {
      if (!isMenuName(name)) 'name': 'invalid',
      if (!isChoiceRange(min: min, max: max, options: options.length))
        'max': 'invalid',
      if (ids.toSet().length != ids.length ||
          options.any((option) => !isMenuName(option.name)))
        'options': 'invalid',
      if (currencies.length > 1 ||
          options.any((option) => !isMenuPrice(option.price.minorUnits)))
        'price': 'invalid',
    };
    return errors.isEmpty
        ? await _ifId(request.id, () => _menu.saveOptionGroup(request, by: by))
        : Err(_invalid(errors));
  }

  /// Deletes a group of options.
  Future<ApiResult<void>> deleteOptionGroup(String id, {required String by}) =>
      _ifId(id, () => _menu.deleteOptionGroup(id, by: by));

  /// Says what a menu from a spreadsheet would change, and changes it if that is
  /// what the admin has accepted.
  Future<ApiResult<MenuImportResult>> import(
    MenuImportRequest request, {
    required String by,
  }) async => Ok(
    await _menu.replaceWith((old) {
      final plan = planMenuImport(
        old,
        request.text,
        isWholeMenu: request.isWholeMenu,
      );
      final result = plan.result.copyWith(basis: basisOf(old));
      return plan.menu != null && result == request.accepted
          ? (
              plan.menu,
              result.hasChanges
                  ? ActivityChangeDto(
                      counts: (
                        added: result.added,
                        changed: result.changed,
                        removed: result.removed.length,
                      ),
                    )
                  : null,
              result.copyWith(isDone: true),
            )
          : (null, null, result);
    }, by: by),
  );

  /// Whether [id] has a character that Postgres cannot even look for.
  static bool _isImpossible(String id) => id.contains('\u0000');

  /// Runs [change], unless [id] has a character that Postgres cannot even look
  /// for. No such id exists.
  static Future<ApiResult<void>> _ifId(
    String? id,
    Future<ApiResult<void>> Function() change,
  ) async => id != null && _isImpossible(id)
      ? Err(ApiError(code: .notFound, message: 'No such id.'))
      : await change();

  static ApiError _invalid(Map<String, String> fields) => ApiError(
    code: .validationFailed,
    message: 'Check ${fields.keys.join(', ')}.',
    fieldErrors: fields,
  );
}
