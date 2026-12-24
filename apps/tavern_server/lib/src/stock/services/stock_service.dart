import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/stock_repository.dart';

/// Checks what staff enter about the stock.
class StockService(
  final StockRepository _stock, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// Everything that the venue counts.
  Future<StockListDto> load() => _stock.load();

  /// Adds something to count, or changes it.
  Future<ApiResult<void>> save(SaveStockItemRequest request) async {
    final SaveStockItemRequest(:id, :containerMl, :lowAt, :uses) = request;
    final name = normalizeStockName(request.name);
    final errors = {
      if (name == null) 'name': 'invalid',
      if (containerMl != null && !isContainerSize(containerMl))
        'containerMl': 'invalid',
      if (!isStockCount(lowAt)) 'lowAt': 'invalid',
      if (uses.any((use) => !isStockUse(use.amount)) ||
          {for (final use in uses) use.itemId}.length != uses.length)
        'uses': 'invalid',
    };
    if (name == null || errors.isNotEmpty) {
      return Err(_invalid(errors));
    }
    // Postgres cannot even look for a NUL character. No such item exists.
    if (uses.any((use) => use.itemId.contains('\u0000'))) {
      return Err(ApiError(code: .notFound, message: 'No such item.'));
    }
    return _announced(
      await _stock.save(
        SaveStockItemRequest(
          id: id,
          name: name,
          containerMl: containerMl,
          lowAt: lowAt,
          uses: uses,
        ),
      ),
    );
  }

  /// Stops counting something.
  Future<ApiResult<void>> delete(String id) async =>
      _announced(await _stock.delete(id));

  ApiResult<void> _announced(ApiResult<void> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }

  static ApiError _invalid(Map<String, String> fields) => ApiError(
    code: .validationFailed,
    message: 'Check ${fields.keys.join(', ')}.',
    fieldErrors: fields,
  );
}
