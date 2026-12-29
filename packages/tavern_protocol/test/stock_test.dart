import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

const _use = StockUseDto(itemId: 'lager', amount: 500);
const _optionUse = StockOptionUseDto(optionId: 'large', amount: 200);

StockItemDto _keg({int inStock = 2, int openMl = 1500, int lowAt = 1}) =>
    StockItemDto(
      id: 's1',
      name: 'Lager keg',
      containerMl: 50000,
      level: StockLevel(inStock: inStock, openMl: openMl),
      lowAt: lowAt,
      uses: const [_use],
      optionUses: const [_optionUse],
      ordering: const StockOrderingDto(supplier: 'Brewery', fillTo: 4),
    );

StockItemDto _bottles(int inStock, {int? fillTo}) => StockItemDto(
  id: 's2',
  name: 'Cola',
  containerMl: null,
  level: StockLevel(inStock: inStock),
  lowAt: 5,
  uses: const [],
  ordering: StockOrderingDto(fillTo: fillTo),
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) =>
    endpoint.decodeRequest(_wire(endpoint.encodeRequest(body)));

void main() {
  test('the list survives the trip', () {
    final list = StockListDto([_keg(), _bottles(-3)]);
    final copy = StockListDto.fromJson(_wire(list.toJson()));
    expect(copy, list);
    expect(copy.hashCode, list.hashCode);
    expect(copy, isNot(StockListDto([_keg(), _bottles(3)])));
    expect(_keg().withLevel(const StockLevel(inStock: 0)), isNot(_keg()));
  });

  test('says what staff have to do', () {
    expect(_keg().isLow, isFalse);
    expect(_keg(inStock: 1).isLow, isTrue);
    expect(_keg().needsNext, isFalse);
    expect(_keg(openMl: 0).needsNext, isTrue);
    expect(_keg(openMl: -20, inStock: 0).needsNext, isFalse);
    expect(_bottles(6).isLow, isFalse);
    expect(_bottles(5).isLow, isTrue);
    expect(_bottles(5).needsNext, isFalse);
  });

  test('says how many to get', () {
    expect(_bottles(5).missing, isNull);
    expect(_bottles(5, fillTo: 24).missing, 19);
    expect(_bottles(-3, fillTo: 24).missing, 24); // Nobody owes any bottles.
    expect(_bottles(24, fillTo: 24).missing, isNull);
    expect(_bottles(5, fillTo: 24), isNot(_bottles(5)));
    expect(_keg().withLevel(const StockLevel(inStock: 1)).missing, 3);
  });

  test('works with a server or an app that knows no suppliers', () {
    final old = _keg().toJson()..remove('ordering');
    expect(
      StockItemDto.fromJson(_wire(old)).ordering,
      const StockOrderingDto(),
    );
    for (final ordering in [
      null,
      const StockOrderingDto(),
      const StockOrderingDto(supplier: 'Brewery', fillTo: 4),
    ]) {
      final request = SaveStockItemRequest(
        id: 's1',
        name: 'Lager',
        containerMl: 50000,
        lowAt: 1,
        uses: const [_use],
        ordering: ordering,
      );
      expect(request.toJson().containsKey('ordering'), ordering != null);
      expect(_send(saveStockItem, request).ordering, ordering);
    }
    expect(
      () => StockOrderingDto.fromJson(const {'supplier': 1}),
      throwsArgumentError,
    );
  });

  test('damaged data names the field', () {
    for (final name in ['id', 'name', 'containerMl', 'inStock', 'openMl']) {
      expect(
        () => StockItemDto.fromJson({..._keg().toJson(), name: 1.5}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name)),
      );
    }
    expect(
      () => StockUseDto.fromJson({..._use.toJson(), 'amount': '500'}),
      throwsArgumentError,
    );
    expect(
      () => StockOptionUseDto.fromJson({..._optionUse.toJson(), 'optionId': 1}),
      throwsArgumentError,
    );
  });

  test('works with a server or an app that knows no options', () {
    final old = _keg().toJson()..remove('optionUses');
    expect(StockItemDto.fromJson(_wire(old)).optionUses, isEmpty);
    for (final optionUses in [
      null,
      const <StockOptionUseDto>[],
      const [_optionUse],
    ]) {
      final request = SaveStockItemRequest(
        id: 's1',
        name: 'Lager',
        containerMl: 50000,
        lowAt: 1,
        uses: const [_use],
        optionUses: optionUses,
      );
      expect(request.toJson().containsKey('optionUses'), optionUses != null);
      expect(_send(saveStockItem, request).optionUses, optionUses);
    }
  });

  test('requests survive the trip', () {
    for (final (id, containerMl) in [(null, null), ('s1', 50000)]) {
      final sent = _send(
        saveStockItem,
        SaveStockItemRequest(
          id: id,
          name: 'Lager',
          containerMl: containerMl,
          lowAt: 1,
          uses: const [_use],
        ),
      );
      expect(
        (sent.id, sent.name, sent.containerMl, sent.lowAt, sent.uses.single),
        (id, 'Lager', containerMl, 1, _use),
      );
    }
    const level = StockLevel(inStock: 3, openMl: 700);
    final count = _send(countStock, const CountStockRequest('s1', level));
    expect((count.id, count.level), ('s1', level));
    final came = _send(receiveStock, const ReceiveStockRequest('s1', count: 4));
    expect((came.id, came.count), ('s1', 4));
    final next = _send(
      openContainer,
      const OpenContainerRequest('s1', inStock: 2),
    );
    expect((next.id, next.inStock), ('s1', 2));
    expect(_send(deleteStockItem, const StockIdRequest('s1')).id, 's1');
  });
}
