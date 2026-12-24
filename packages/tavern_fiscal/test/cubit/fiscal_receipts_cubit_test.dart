import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

final offline = ApiError(code: .networkError, message: 'Offline');

void main() {
  late FakeFiscalRepository repository;
  late FiscalReceiptsCubit cubit;
  late int refusals;
  setUp(() {
    repository = FakeFiscalRepository(
      all: [
        sampleReceipt('1', problem: .unclear),
        sampleReceipt('2', status: .issued),
      ],
    );
    refusals = 0;
    cubit = FiscalReceiptsCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  FiscalReceiptsReady ready() => cubit.state as FiscalReceiptsReady;

  test('loads, also after an error', () async {
    repository.errors.add(offline);
    await cubit.refresh();
    expect(cubit.state, FiscalReceiptsFailure(offline));
    await cubit.refresh();
    expect(ready().needsStaff, 1);
    expect(ready().all.receipts, hasLength(2));
  });

  test('keeps the receipts when a later fetch fails', () async {
    await cubit.refresh();
    repository.errors.add(offline);
    await cubit.refresh();
    expect(ready().isOutdated, isTrue);
    expect(ready().all.receipts, hasLength(2));
    await cubit.refresh();
    expect(ready().isOutdated, isFalse);
  });

  test('fetches after events about receipts and bills only', () async {
    cubit.start();
    await pumpEventQueue();
    for (final (type, isFetched) in [
      (fiscalChangedEvent, true),
      (billsChangedEvent, true),
      ('other.changed', false),
    ]) {
      repository.all = [];
      await cubit.refresh();
      repository
        ..all = [sampleReceipt('1')]
        ..sayChanged(type);
      await pumpEventQueue();
      expect(ready().needsStaff, isFetched ? 1 : 0, reason: type);
    }
  });

  test('says that it is out of date when the server is gone', () async {
    cubit.start();
    await pumpEventQueue();
    repository
      ..errors.add(offline)
      ..say(const LiveLost());
    await pumpEventQueue();
    expect(ready().isOutdated, isTrue);
  });

  test('stops listening when it closes', () async {
    cubit.start();
    await pumpEventQueue();
    expect(repository.isListening, isTrue);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  test('fetches again when something changes during a fetch', () async {
    final gate = Completer<void>();
    repository.delay = gate.future;
    final first = cubit.refresh();
    final second = cubit.refresh();
    repository.errors.add(offline);
    gate.complete();
    await (first, second).wait;
    // The first answer is good, and only a second fetch meets the error.
    expect(ready().isOutdated, isTrue);
  });

  test('sends a receipt again once, with the version it was shown', () async {
    await cubit.refresh();
    final receipt = ready().all.receipts.first;
    final gate = Completer<void>();
    repository.delay = gate.future;
    final first = cubit.retry(receipt, isNotInTill: true);
    expect(ready().busy, {'1'});
    expect(await cubit.retry(receipt, isNotInTill: true), isNull);
    gate.complete();
    expect(await first, isNull);
    expect(repository.retries, hasLength(1));
    expect(repository.retries.single.version, 7);
    expect(repository.retries.single.isNotInTill, isTrue);
    expect(ready().busy, isEmpty);
    expect(ready().needsStaff, 0);
  });

  test('a correction needs staff until somebody has made it', () async {
    repository.corrections = [sampleCorrection(1, .undo)];
    await cubit.refresh();
    expect(ready().needsStaff, 2);
    final correction = ready().all.corrections.single;
    repository.errors.add(offline);
    expect(await cubit.finishCorrection(correction), offline);
    expect(ready().needsStaff, 2);
    final first = cubit.finishCorrection(correction);
    expect(ready().busy, {'correction 1'});
    expect(await first, isNull);
    expect(ready().needsStaff, 1);
    expect(ready().busy, isEmpty);
  });

  test('says why a change failed, and fetches what is true now', () async {
    await cubit.refresh();
    final conflict = ApiError(code: .conflict, message: 'Changed');
    repository.errors.add(conflict);
    final receipt = ready().all.receipts.first;
    repository.all = [sampleReceipt('1', status: .issued)];
    expect(await cubit.finishByHand(receipt), conflict);
    expect(repository.byHand, isEmpty);
    expect(ready().needsStaff, 0);
  });

  test('says when this person may not do it', () async {
    await cubit.refresh();
    repository.errors.add(ApiError(code: .unauthorized, message: 'Signed out'));
    await cubit.finishByHand(ready().all.receipts.first);
    expect(refusals, 1);
  });

  test('takes a bill over with the version it was shown', () async {
    await cubit.refresh();
    final receipt = ready().all.receipts.first;
    expect(await cubit.finishByHand(receipt), isNull);
    expect(repository.byHand.single.billId, '1');
    expect(repository.byHand.single.version, 7);
    expect(ready().needsStaff, 0);
  });
}
