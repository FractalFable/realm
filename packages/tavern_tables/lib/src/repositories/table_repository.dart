import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and changes the venue's tables. The server lets only admins do that.
abstract interface class TableRepository {
  /// Fetches every table.
  Future<ApiResult<TableListDto>> fetch();

  /// Adds or changes a table.
  Future<ApiResult<void>> save(SaveTableRequest request);

  /// Gives a table another code, so that the printed one stops working.
  Future<ApiResult<void>> renewCode(String id);

  /// Removes a table.
  Future<ApiResult<void>> delete(String id);
}

/// Talks to the Tavern server.
final class ApiTableRepository implements TableRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiTableRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<TableListDto>> fetch() =>
      _api.call(getTables, const EmptyPayload());

  @override
  Future<ApiResult<void>> save(SaveTableRequest request) =>
      _api.call(saveTable, request);

  @override
  Future<ApiResult<void>> renewCode(String id) =>
      _api.call(renewTableCode, TableIdRequest(id));

  @override
  Future<ApiResult<void>> delete(String id) =>
      _api.call(deleteTable, TableIdRequest(id));
}

/// Keeps tables in memory. For tests and previews.
///
/// It neither sorts nor checks as the server does: put errors in [errors].
class FakeTableRepository implements TableRepository {
  /// Creates a fake with [tables].
  FakeTableRepository(this.tables);

  /// The tables as they are now.
  List<TableDto> tables;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  int _added = 0;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<TableListDto>> fetch() =>
      _answer(() => TableListDto(tables));

  @override
  Future<ApiResult<void>> save(SaveTableRequest request) => _answer(() {
    TableDto saved(String id, TableCode code) =>
        TableDto(id: id, name: request.name, zone: request.zone, code: code);
    tables = [
      for (final table in tables)
        if (table.id == request.id) saved(table.id, table.code) else table,
      if (request.id == null) saved('new-${++_added}', .random()),
    ];
  });

  @override
  Future<ApiResult<void>> renewCode(String id) => _answer(() {
    tables = [
      for (final table in tables)
        if (table.id == id) table.copyWith(code: .random()) else table,
    ];
  });

  @override
  Future<ApiResult<void>> delete(String id) => _answer(() {
    tables = [
      for (final table in tables)
        if (table.id != id) table,
    ];
  });
}
