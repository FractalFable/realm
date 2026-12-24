import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_tickets/tavern_tickets.dart';

import '../sample.dart';

void main() {
  late FakeTicketRepository repository;
  late TicketsCubit cubit;
  late int rings;
  late int refusals;
  setUp(() {
    repository = FakeTicketRepository([
      sampleTicket(1),
      sampleTicket(1, station: .bar),
    ]);
    rings = refusals = 0;
    cubit = TicketsCubit(
      repository,
      station: .kitchen,
      onNewTicket: () => rings++,
      onRefused: () => refusals++,
    );
    addTearDown(repository.close);
  });
  String? numbers() =>
      cubit.state.tickets?.map((ticket) => ticket.number).join(' ');

  Future<void> connect() async {
    cubit.start();
    repository.say(const LiveConnected());
    await pumpEventQueue();
  }

  test('rings once for each new ticket of its own station', () async {
    await connect();
    expect((numbers(), rings, cubit.state.isLive), ('1', 0, true));
    repository
      ..tickets = [...repository.tickets, sampleTicket(2, station: .bar)]
      ..sayChanged();
    await pumpEventQueue();
    expect((numbers(), rings), ('1', 0));
    repository
      ..tickets = [...repository.tickets, sampleTicket(3), sampleTicket(4)]
      ..sayChanged();
    await pumpEventQueue();
    expect((numbers(), rings), ('1 3 4', 1));
    repository.sayChanged();
    await pumpEventQueue();
    expect(rings, 1);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  testWidgets('asks now and then while there is no connection', (tester) async {
    cubit.start();
    await tester.pump();
    expect(repository.fetches, 1);
    repository.errors.add(offline);
    await tester.pump(cubit.pollEvery);
    expect((numbers(), cubit.state.error), ('1', offline));
    await tester.pump(cubit.pollEvery);
    expect(cubit.state.error, isNull);
    repository.say(const LiveConnected());
    await tester.pump();
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 4);
    unawaited(cubit.close());
    await tester.pump();
  });

  test('finishes only its own part, and only once at a time', () async {
    await connect();
    final gate = Completer<void>();
    repository.delay = gate.future;
    final ticket = cubit.state.tickets!.single;
    final first = cubit.finish(ticket);
    expect(cubit.state.finishing, {'o1'});
    expect(await cubit.finish(ticket), isNull);
    gate.complete();
    expect(await first, isNull);
    expect(numbers(), '');
    expect(cubit.state.finishing, isEmpty);
    expect(repository.tickets.single.station.name, 'bar');
  });

  test('says what went wrong, and looks again', () async {
    await connect();
    final ticket = cubit.state.tickets!.single;
    final conflict = ApiError(code: .conflict, message: 'Cancelled.');
    repository
      ..tickets = []
      ..errors.add(conflict);
    expect(await cubit.finish(ticket), conflict);
    expect((numbers(), refusals), ('', 0));
  });

  test('reports a refusal also after it has closed', () async {
    await connect();
    repository.errors.add(ApiError(code: .unauthorized, message: 'Who?'));
    final result = cubit.finish(cubit.state.tickets!.single);
    await cubit.close();
    expect(await result, isNull);
    expect(refusals, 1);
  });

  test('reports a refused fetch once, also after it has closed', () async {
    await connect();
    repository.errors.add(ApiError(code: .unauthorized, message: 'Who?'));
    await cubit.refresh();
    expect(refusals, 1);
    repository.errors.add(ApiError(code: .forbidden, message: 'No.'));
    final late = cubit.refresh();
    await cubit.close();
    await late;
    expect(refusals, 2);
  });
}
