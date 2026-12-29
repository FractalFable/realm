import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and changes the stock. The server lets all staff count, and only
/// admins say what there is to count.
abstract interface class StockRepository {
  /// Fetches everything that the venue counts.
  Future<ApiResult<StockListDto>> fetch();

  /// Fetches the menu, for the names of the items that take from the stock.
  Future<ApiResult<MenuDto>> fetchMenu();

  /// Says how much there really is.
  Future<ApiResult<void>> count(String id, StockLevel level);

  /// Adds [count] pieces or full containers that were delivered.
  Future<ApiResult<void>> receive(String id, int count);

  /// Opens the next container, if there are still [inStock] full ones.
  Future<ApiResult<void>> openNext(String id, {required int inStock});

  /// Adds something to count, or changes it.
  Future<ApiResult<void>> save(SaveStockItemRequest request);

  /// Stops counting something.
  Future<ApiResult<void>> delete(String id);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiStockRepository implements StockRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiStockRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<StockListDto>> fetch() =>
      _api.call(getStock, const EmptyPayload());

  @override
  Future<ApiResult<MenuDto>> fetchMenu() =>
      _api.call(getMenu, const EmptyPayload());

  @override
  Future<ApiResult<void>> count(String id, StockLevel level) =>
      _api.call(countStock, CountStockRequest(id, level));

  @override
  Future<ApiResult<void>> receive(String id, int count) =>
      _api.call(receiveStock, ReceiveStockRequest(id, count: count));

  @override
  Future<ApiResult<void>> openNext(String id, {required int inStock}) =>
      _api.call(openContainer, OpenContainerRequest(id, inStock: inStock));

  @override
  Future<ApiResult<void>> save(SaveStockItemRequest request) =>
      _api.call(saveStockItem, request);

  @override
  Future<ApiResult<void>> delete(String id) =>
      _api.call(deleteStockItem, StockIdRequest(id));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps the stock in memory. For tests and previews.
///
/// It neither sorts nor checks as the server does: put errors in [errors].
class FakeStockRepository implements StockRepository {
  /// Creates a fake with [items], used by what is on the [menu].
  FakeStockRepository({this.items = const [], MenuDto? menu})
    : menu = menu ?? MenuDto(categories: const []);

  /// What there is now.
  List<StockItemDto> items;

  /// The menu as it is now.
  MenuDto menu;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the stock was fetched.
  int fetches = 0;

  int _added = 0;
  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Sends an event of this [type], as the server does.
  void sayEvent(String type) => say(
    LiveReceived(
      LiveEvent(type: type, eventId: '1', occurredAt: DateTime.now()),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final value = error == null ? run() : null;
    await delay;
    return error == null ? Ok(value as T) : Err(error);
  }

  Future<ApiResult<void>> _change(
    String id,
    StockItemDto Function(StockItemDto item) change,
  ) => _answer<void>(
    () => items = [
      for (final item in items)
        if (item.id == id) change(item) else item,
    ],
  );

  @override
  Future<ApiResult<StockListDto>> fetch() {
    fetches++;
    return _answer(() => StockListDto(items));
  }

  @override
  Future<ApiResult<MenuDto>> fetchMenu() => _answer(() => menu);

  @override
  Future<ApiResult<void>> count(String id, StockLevel level) =>
      _change(id, (item) => item.withLevel(level));

  @override
  Future<ApiResult<void>> receive(String id, int count) => _change(
    id,
    (item) => item.withLevel(
      StockLevel(
        inStock: item.level.inStock + count,
        openMl: item.level.openMl,
      ),
    ),
  );

  @override
  Future<ApiResult<void>> openNext(String id, {required int inStock}) =>
      _change(
        id,
        (item) => item.withLevel(
          StockLevel(
            inStock: inStock > 0 ? inStock - 1 : 0,
            openMl: item.containerMl!,
          ),
        ),
      );

  @override
  Future<ApiResult<void>> save(SaveStockItemRequest request) => _answer<void>(
    () {
      final old = items.where((item) => item.id == request.id).firstOrNull;
      final saved = StockItemDto(
        id: old?.id ?? 'new-${++_added}',
        name: request.name,
        containerMl: request.containerMl,
        level: old?.level ?? const StockLevel(inStock: 0),
        lowAt: request.lowAt,
        uses: request.uses,
        optionUses: request.optionUses ?? old?.optionUses ?? const [],
        ordering: request.ordering ?? old?.ordering ?? const StockOrderingDto(),
      );
      items = [
        for (final item in items)
          if (item.id == saved.id) saved else item,
        if (old == null) saved,
      ];
    },
  );

  @override
  Future<ApiResult<void>> delete(String id) => _answer<void>(
    () => items = [
      for (final item in items)
        if (item.id != id) item,
    ],
  );

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
