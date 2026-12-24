import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_edit_repository.dart';

/// Checks what staff enter before it goes on the menu.
class MenuEditService(final MenuEditRepository _menu) {
  /// Marks an item as sold out or available.
  Future<ApiResult<void>> setAvailability(SetAvailabilityRequest request) =>
      _ifId(
        request.id,
        () => _menu.setAvailability(request.id, value: request.isAvailable),
      );

  /// Adds or changes an item.
  Future<ApiResult<void>> saveItem(SaveMenuItemRequest request) async {
    final description = request.description;
    final errors = {
      if (!isMenuName(request.name)) 'name': 'invalid',
      if (description != null && !isMenuDescription(description))
        'description': 'invalid',
      if (!isMenuPrice(request.price.minorUnits)) 'price': 'invalid',
    };
    return errors.isEmpty
        ? await _ifId(
            request.categoryId,
            () => _ifId(request.id, () => _menu.saveItem(request)),
          )
        : Err(_invalid(errors));
  }

  /// Moves an item within its category.
  Future<ApiResult<void>> moveItem(MoveMenuEntryRequest request) =>
      _ifId(request.id, () => _menu.moveItem(request.id, isUp: request.isUp));

  /// Deletes an item.
  Future<ApiResult<void>> deleteItem(String id) =>
      _ifId(id, () => _menu.deleteItem(id));

  /// Adds or changes a category.
  Future<ApiResult<void>> saveCategory(SaveMenuCategoryRequest request) async =>
      isMenuName(request.name)
      ? await _ifId(request.id, () => _menu.saveCategory(request))
      : Err(_invalid(const {'name': 'invalid'}));

  /// Moves a category.
  Future<ApiResult<void>> moveCategory(MoveMenuEntryRequest request) => _ifId(
    request.id,
    () => _menu.moveCategory(request.id, isUp: request.isUp),
  );

  /// Deletes an empty category.
  Future<ApiResult<void>> deleteCategory(String id) =>
      _ifId(id, () => _menu.deleteCategory(id));

  /// Runs [change], unless [id] has a character that Postgres cannot even look
  /// for. No such id exists.
  static Future<ApiResult<void>> _ifId(
    String? id,
    Future<ApiResult<void>> Function() change,
  ) async => id != null && id.contains('\u0000')
      ? Err(ApiError(code: .notFound, message: 'No such id.'))
      : await change();

  static ApiError _invalid(Map<String, String> fields) => ApiError(
    code: .validationFailed,
    message: 'Check ${fields.keys.join(', ')}.',
    fieldErrors: fields,
  );
}
