import 'dart:async';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_scan/src/cubit/scan_cubit.dart';
import 'package:corsair_scan/src/cubit/scan_state.dart';
import 'package:corsair_scan/src/scanned_deck.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'scan_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = buildDefaultCorsairCatalog();
  final deck = catalog.starterDecks.first.deck;
  final leaderId = deck.leaderId;
  final [first, second, ...] = deck.mainDeck;
  final otherLeader = catalog.manifest.cards
      .firstWhere((card) => card.type == .leader && card.id != leaderId)
      .id;

  late FakeScans scans;
  late FakeCardPrints prints;
  late ScanCubit cubit;
  late Uint8List file;

  setUp(() async {
    scans = FakeScans();
    prints = FakeCardPrints();
    cubit = ScanCubit(catalog: catalog, prints: prints, startScan: scans.start);
    file = await pictureFile(40, 60);
  });
  tearDown(() => cubit.close());

  Future<void> until(bool Function() isSo) async {
    while (!isSo()) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<ScanReady> ready(List<ReadCard> cards) async {
    final reading = cubit.read(file);
    await until(() => scans.started.isNotEmpty);
    scans.started.last.answer.complete(cards);
    await reading;
    return cubit.state as ScanReady;
  }

  test('gives the deck in a picture', () async {
    final state = await ready([
      readCard(leaderId, copies: 1),
      readCard(first.cardId, copies: first.count),
    ]);
    final job = scans.started.single.job;
    expect((job.width, job.height, job.deckSize), (40, 60, 50));
    expect(job.rgba, hasLength(40 * 60 * 4));
    expect(state.deck.unclear, 0);
    expect(state.deck.size, first.count);
    final list = state.deck.toDeckList(catalog)!;
    expect(list.leaderId, leaderId);
    expect(list.name, catalog[leaderId]!.nameWithId);
    expect(list.mainDeck.single.cardId, first.cardId);
  });

  test('lets the player fix what is wrong', () async {
    await ready([
      readCard(first.cardId),
      readCard(second.cardId, copies: 2, areCopiesSure: false),
    ]);
    ScannedDeck view() => (cubit.state as ScanReady).deck;
    List<String> ids() => [for (final card in view().cards) card.cardId];
    expect(view().unclear, 1);
    expect(view().leader, isNull);
    expect(view().toDeckList(catalog), isNull);
    // What was unclear comes first, and stays there.
    expect(ids(), [second.cardId, first.cardId]);
    cubit
      ..setLeader(leaderId)
      ..setCopies(0, 3);
    expect(view().unclear, 0);
    expect(ids(), [second.cardId, first.cardId]);
    cubit
      ..addCard(first.cardId)
      ..setCopies(0, 0);
    final list = view().toDeckList(catalog)!;
    expect(list.leaderId, leaderId);
    expect(
      [for (final entry in list.mainDeck) (entry.cardId, entry.count)],
      [(first.cardId, 5)],
    );
  });

  test('prefers cards that may be in a deck with the Leader', () async {
    final leader = catalog[leaderId]!;
    final other = catalog.manifest.cards.firstWhere(
      (card) => card.type != .leader && !catalog.allowsInDeck(card, leader),
    );
    await ready([
      readCard(leaderId, copies: 1),
      readCard(other.id, isCardSure: false, others: [first.cardId]),
      readCard(other.id),
    ]);
    final cards = (cubit.state as ScanReady).deck.cards;
    expect(cards[0].cardId, first.cardId);
    expect(cards[0].isUnclear, isTrue);
    // A card that is clear stays, but the player should know.
    expect(cards[1].cardId, other.id);
    expect(cards[1].isUnclear, isTrue);
    cubit
      ..confirm(0)
      ..confirm(1);
    expect((cubit.state as ScanReady).deck.unclear, 0);
  });

  test('asks which of two Leaders it is', () async {
    await ready([
      readCard(leaderId, copies: 1, isCardSure: false),
      readCard(otherLeader, copies: 1),
    ]);
    final leader = (cubit.state as ScanReady).deck.leader!;
    expect(leader.cardId, otherLeader);
    expect(leader.isUnclear, isTrue);
  });

  test('says why there is no deck', () async {
    Future<String> problem() async {
      final before = scans.started.length;
      final reading = cubit.read(file);
      await until(() => scans.started.length > before);
      scans.started.last.answer.complete(const []);
      await reading;
      return (cubit.state as ScanWaiting).problem!;
    }

    expect(await problem(), contains('only lists'));
    prints.prints = Ok(Uint8List(3));
    expect(await problem(), contains('Sharp and straight'));
    expect(scans.started.last.job.prints, hasLength(3));
    prints.prints = Err(ApiError(code: .networkError, message: 'Gone.'));
    expect(await problem(), contains('the server did not send'));
    prints.prints = Err(ApiError(code: .unauthorized, message: 'Who?'));
    expect(await problem(), contains('Sign in'));
    await cubit.read(Uint8List.fromList([1, 2, 3]));
    expect((cubit.state as ScanWaiting).problem, contains('not a picture'));
    await cubit.read(null);
    expect((cubit.state as ScanWaiting).problem, contains('not a picture'));
  });

  test('says so when the reader breaks', () async {
    final errors = <Object>[];
    final reading = cubit.read(file);
    await until(() => scans.started.isNotEmpty);
    runZonedGuarded(
      () => scans.started.single.answer.completeError(StateError('broken')),
      (error, _) => errors.add(error),
    );
    await reading;
    expect((cubit.state as ScanWaiting).problem, contains('went wrong'));
    expect(errors, isEmpty);
  });

  test('forgets a picture whose answer comes too late', () async {
    final slow = cubit.read(file);
    await until(() => scans.started.isNotEmpty);
    cubit.startOver();
    expect(scans.stopped, 1);
    final next = cubit.read(file);
    await until(() => scans.started.length == 2);
    scans.started.first.answer.complete([readCard(second.cardId)]);
    await slow;
    expect(cubit.state, isA<ScanReading>());
    scans.started.last.answer.complete([readCard(first.cardId)]);
    await next;
    expect((cubit.state as ScanReady).deck.cards.single.cardId, first.cardId);
  });

  test('stops when the dialog closes', () async {
    final reading = cubit.read(file);
    await until(() => scans.started.isNotEmpty);
    await cubit.close();
    expect(scans.stopped, 1);
    scans.started.single.answer.complete([readCard(first.cardId)]);
    await reading;
  });
}
