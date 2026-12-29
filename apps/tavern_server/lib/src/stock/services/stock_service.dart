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
    final SaveStockItemRequest(:id, :containerMl, :lowAt) = request;
    final SaveStockItemRequest(:optionUses, :ordering) = request;
    final fillTo = ordering?.fillTo;
    final supplier = switch (ordering?.supplier) {
      final typed? => normalizeStockName(typed),
      null => null,
    };
    final uses = [
      [for (final use in request.uses) (use.itemId, use.amount)],
      [
        for (final use in optionUses ?? const <StockOptionUseDto>[])
          (use.optionId, use.amount),
      ],
    ];
    final name = normalizeStockName(request.name);
    final errors = {
      if (name == null) 'name': 'invalid',
      if (containerMl != null && !isContainerSize(containerMl))
        'containerMl': 'invalid',
      if (!isStockCount(lowAt)) 'lowAt': 'invalid',
      if (!uses.every(_areUses)) 'uses': 'invalid',
      if (ordering?.supplier != null && supplier == null) 'supplier': 'invalid',
      if (fillTo != null && !isStockTarget(fillTo, lowAt: lowAt))
        'fillTo': 'invalid',
    };
    if (name == null || errors.isNotEmpty) {
      return Err(_invalid(errors));
    }
    // Postgres cannot even look for a NUL character. No such item exists.
    if (uses.expand((u) => u).any((use) => use.$1.contains('\u0000'))) {
      return Err(ApiError(code: .notFound, message: 'No such item.'));
    }
    return _announced(
      await _stock.save(
        SaveStockItemRequest(
          id: id,
          name: name,
          containerMl: containerMl,
          lowAt: lowAt,
          uses: request.uses,
          optionUses: optionUses,
          ordering: ordering == null
              ? null
              : StockOrderingDto(supplier: supplier, fillTo: fillTo),
        ),
      ),
    );
  }

  /// Stops counting something.
  Future<ApiResult<void>> delete(String id) async =>
      _announced(await _stock.delete(id));

  /// Stores how much there really is.
  Future<ApiResult<void>> count(
    CountStockRequest request, {
    required String accountId,
  }) async {
    final CountStockRequest(:id, :level) = request;
    final errors = {
      if (!isStockCount(level.inStock)) 'inStock': 'invalid',
      if (level.openMl != 0 && !isContainerSize(level.openMl))
        'openMl': 'invalid',
    };
    return errors.isEmpty
        ? _announced(await _stock.count(id, level, accountId: accountId))
        : Err(_invalid(errors));
  }

  /// Adds what was delivered.
  Future<ApiResult<void>> receive(
    ReceiveStockRequest request, {
    required String accountId,
  }) async {
    final ReceiveStockRequest(:id, :count) = request;
    return count > 0 && isStockCount(count)
        ? _announced(await _stock.receive(id, count, accountId: accountId))
        : Err(_invalid(const {'count': 'invalid'}));
  }

  /// Opens the next container.
  Future<ApiResult<void>> openNext(
    OpenContainerRequest request, {
    required String accountId,
  }) async => _announced(
    await _stock.openNext(
      request.id,
      inStock: request.inStock,
      accountId: accountId,
    ),
  );

  ApiResult<void> _announced(ApiResult<void> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }

  /// Whether each id is there once, with an amount that can be.
  static bool _areUses(List<(String id, int amount)> uses) =>
      uses.every((use) => isStockUse(use.$2)) &&
      {for (final (id, _) in uses) id}.length == uses.length;

  static ApiError _invalid(Map<String, String> fields) => ApiError(
    code: .validationFailed,
    message: 'Check ${fields.keys.join(', ')}.',
    fieldErrors: fields,
  );
}
