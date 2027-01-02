import 'dart:ui' as ui;

import 'package:corsair_scan/src/market/market_comparison.dart';
import 'package:corsair_scan/src/market/market_state.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter_test/flutter_test.dart';

import 'scan_fakes.dart';

void main() {
  late ui.Image picture;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    picture = await recorder.endRecording().toImage(1, 1);
  });

  List<MarketGroup> groupsOf(List<MarketPage> pages) => groupShots([
    for (final (id, page) in pages.indexed)
      ShotReady(id: id, picture: picture, page: page),
  ]);

  /// What is left of each want, list by list.
  List<List<int>> left(List<MarketPage> pages, {bool isShared = false}) {
    final groups = groupsOf(pages);
    final (:wants, unused: _) = compareOrders(groups, isShared: isShared);
    return [
      for (final group in groups)
        if (group.kind == .wants)
          [for (final placed in group.rows) wants[placed.place]!.left],
    ];
  }

  MarketPage order(List<MarketRow> rows) => marketPage(.order, rows);
  MarketPage wants(List<MarketRow> rows) => marketPage(.wants, rows);

  test('takes the cards of all orders off a list', () {
    final pages = [
      order([marketRow('A', 1), marketRow('B', 8)]),
      wants([marketRow('A', 4), marketRow('B', 4), marketRow('C', 2)]),
      order([marketRow('A', 2)]),
    ];
    expect(left(pages), [
      [1, 0, 2],
    ]);
    expect(compareOrders(groupsOf(pages), isShared: false).unused, {'B': 4});
  });

  test('an ordered copy counts for one list, the first that wants it', () {
    expect(
      left([
        wants([marketRow('A', 4)]),
        wants([marketRow('A', 4)]),
        order([marketRow('A', 5)]),
      ]),
      [
        [0],
        [3],
      ],
    );
  });

  test('lists that share their cards need only as many as one of them', () {
    final pages = [
      wants([marketRow('A', 2), marketRow('B', 4)]),
      wants([marketRow('A', 4), marketRow('B', 4)]),
      order([marketRow('A', 1), marketRow('C', 1)]),
    ];
    expect(left(pages, isShared: true), [
      [1, 4],
      [2, 0],
    ]);
    final comparison = compareOrders(groupsOf(pages), isShared: true);
    final second = comparison.wants[(shot: 1, index: 0)]!;
    expect((second.ordered, second.elsewhere), (1, 1));
    expect(comparison.unused, {'C': 1});
  });

  test('a want with a version takes only that one, and comes first', () {
    final pages = [
      wants([marketRow('A', 2)]),
      wants([marketRow('A', 2, version: 1)]),
      order([marketRow('A', 2, version: 1), marketRow('A', 1, version: 2)]),
    ];
    expect(left(pages), [
      [1],
      [0],
    ]);
  });

  test('a screenshot without a head goes on with the one before', () {
    final groups = groupsOf([
      marketPage(.order, [marketRow('A', 1), marketRow('B', 2)], stated: 6),
      wants([marketRow('A', 1)]),
      // The player did not scroll far enough, so this row is there twice.
      marketPage(.order, [
        marketRow('B', 2),
        marketRow('C', 3),
      ], isStart: false),
    ]);
    expect(groups, hasLength(2));
    expect(groups.first.shots, [0, 2]);
    expect(groups.first.copies, 6);
    expect(groups.first.isSure, isTrue);
  });

  test('is not sure of what does not add up or is unclear', () {
    MarketGroup group(MarketPage page) => groupsOf([page]).single;
    expect(group(order([marketRow('A', 1)])).isSure, isTrue);
    final short = group(marketPage(.order, [marketRow('A', 1)], stated: 3));
    expect((short.isSure, short.missingCopies), (false, 2));
    final cut = group(marketPage(.wants, [marketRow('A', 1)], isStart: false));
    expect((cut.isSure, cut.isCounted), (false, false));
    final unclear = group(
      order([
        marketRow('A', 1, doubts: {.copies}),
        marketRow('B', 1, doubts: {.price}),
      ]),
    );
    expect(unclear.isSure, isFalse);
    expect(unclear.unclear.single.row.cardId, 'A');
    final pricy = group(
      MarketPage(
        kind: .order,
        isStart: true,
        rows: [marketRow('A', 2, cents: 15)],
        statedCopies: 2,
        statedCents: 40,
      ),
    );
    expect((pricy.isSure, pricy.isPriceWrong), (false, true));
  });

  test('a list does not share cards with itself', () {
    final twice = [marketRow('A', 2), marketRow('A', 2)];
    expect(left([wants(twice)], isShared: true), [
      [2, 2],
    ]);
    expect(
      left([
        wants(twice),
        order([marketRow('A', 2)]),
      ], isShared: true),
      [
        [0, 2],
      ],
    );
    // The other list needs three, and one more must be that version.
    final pages = [
      wants([marketRow('A', 2, version: 1), marketRow('A', 2)]),
      wants([marketRow('A', 3)]),
    ];
    expect(left(pages, isShared: true), [
      [2, 2],
      [0],
    ]);
  });

  test('finds rows that are in both, also where one was hard to read', () {
    final b = marketRow('B', 2);
    final unread = marketRow(null, 0, doubts: {.card, .copies});
    final groups = groupsOf([
      marketPage(.order, [marketRow('A', 1), b, unread], stated: 8),
      marketPage(.order, [
        b,
        marketRow('C', 3),
        marketRow('D', 2),
      ], isStart: false),
    ]);
    expect(
      [for (final p in groups.single.rows) p.row.cardId],
      ['A', 'B', 'C', 'D'],
    );
    expect(groups.single.isSure, isTrue);
    // Nothing clear is the same, so both stay, to be looked at.
    final apart = groupsOf([
      marketPage(.order, [marketRow('A', 1), unread]),
      marketPage(.order, [marketRow('C', 3)], isStart: false),
    ]);
    expect(apart.single.rows, hasLength(3));
  });

  test('two screenshots with the same head are one order', () {
    final [a, b, c] = [for (final id in 'ABC'.split('')) marketRow(id, 2)];
    expect(
      groupsOf([
        marketPage(.order, [a, b], stated: 6),
        marketPage(.order, [b, c], stated: 6),
      ]).single.copies,
      6,
    );
    // Two lists that are complete can have the same size and share a card.
    expect(
      groupsOf([
        wants([a, b]),
        wants([b, c]),
      ]),
      hasLength(2),
    );
  });

  test('a price that the player cannot give is no mistake', () {
    final group = groupShots([
      ShotReady(
        id: 0,
        picture: picture,
        page: MarketPage(
          kind: .order,
          isStart: true,
          rows: [marketRow('A', 2, cents: 15)],
          statedCopies: 3,
          statedCents: 40,
        ),
        added: [marketRow('B', 1)],
      ),
    ]).single;
    expect((group.isPriceWrong, group.isSure), (false, true));
  });

  test('takes the best of a row in two screenshots', () {
    final group = groupsOf([
      MarketPage(
        kind: .order,
        isStart: true,
        rows: [
          marketRow('A', 2, cents: 10),
          marketRow('B', 1, doubts: {.price}),
          marketRow(null, 0, doubts: {.card, .copies, .price}),
        ],
        statedCopies: 4,
        statedCents: 90,
      ),
      // The value at the top is cut off here.
      MarketPage(
        kind: .order,
        isStart: true,
        rows: [marketRow('B', 1, cents: 30), marketRow('C', 1, cents: 40)],
        statedCopies: 4,
      ),
    ]).single;
    expect((group.copies, group.cents, group.isSure), (4, 90, true));
    // The picture of the row is the one in which it was clear.
    expect(group.rows.last.place, (shot: 1, index: 1));
  });

  test('a want that could not be read never counts as done', () {
    final groups = groupsOf([
      order([marketRow('A', 2)]),
      wants([
        marketRow('A', 0, doubts: {.copies}),
        marketRow(null, 2, doubts: {.card}),
      ]),
    ]);
    expect(compareOrders(groups, isShared: false).wants, isEmpty);
  });
}
