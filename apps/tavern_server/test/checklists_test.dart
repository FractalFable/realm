import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show ServerException;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  // Open all day, so that it is open now wherever the test runs.
  final now = DateTime.now().toUtc();
  final today = DateTime.utc(now.year, now.month, now.day);
  ChecklistSchedule schedule({int? every, String starts = '00:00'}) =>
      ChecklistSchedule(
        days: Weekday.values.toSet(),
        hours: .parse(opens: starts, closes: '00:00'),
        everyMinutes: every,
      );
  Future<ApiResult<void>> save(
    String name, {
    String? id,
    List<String> tasks = const ['Lights', 'Till'],
    ChecklistSchedule? times,
    Browser? by,
  }) => (by ?? venue.boss).call(
    saveChecklist,
    SaveChecklistRequest(
      id: id,
      name: name,
      tasks: tasks,
      schedule: times ?? schedule(),
    ),
  );
  Future<ChecklistsDto> load() async =>
      (await venue.waiter.call(getChecklists, _none)).valueOrNull!;
  Future<ChecklistDto> add(String name, {ChecklistSchedule? times}) async {
    expect((await save(name, times: times)).isOk, isTrue);
    return (await load()).checklists.firstWhere(
      (list) => list.name == name.trim(),
    );
  }

  Future<ApiResult<void>> tick(
    String id, {
    String task = 'Lights',
    DateTime? day,
    int start = 0,
    bool isDone = true,
    Browser? by,
  }) => (by ?? venue.waiter).call(
    tickTask,
    TickTaskRequest(
      checklistId: id,
      day: day ?? today,
      startMinute: start,
      task: task,
      isDone: isDone,
    ),
  );

  /// Listens like a waiter's screen. The answer says what it heard until then.
  Future<Future<List<Object?>> Function()> listen() async {
    final socket = await venue.waiter.listen();
    final heard = socket
        .map((text) => (jsonDecode(text as String) as Map)['type'])
        .where((type) => type != LiveEvent.heartbeat)
        .takeWhile((type) => type != 'end')
        .toList();
    return () async {
      venue.database.live.publish('end');
      final types = await heard;
      await socket.close();
      return types;
    };
  }

  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);
  Future<List<List<Object?>>> run(String sql) async {
    final pool = openDatabase(venue.databaseUrl);
    try {
      return await pool.execute(sql);
    } finally {
      await pool.close();
    }
  }

  test('an admin writes a list, and staff tick it off', () async {
    expect(await load(), ChecklistsDto(checklists: [], ticks: []));
    final list = await add(' Opening ', times: schedule(every: 720));
    expect(list.name, 'Opening');
    expect(list.tasks, ['Lights', 'Till']);
    expect(list.schedule, schedule(every: 720));

    expect((await tick(list.id)).isOk, isTrue);
    expect((await tick(list.id, task: 'Till', by: venue.boss)).isOk, isTrue);
    expect((await tick(list.id, start: 720)).isOk, isTrue);
    final ticks = (await load()).ticks;
    expect(
      [for (final tick in ticks) (tick.task, tick.startMinute, tick.doneBy)],
      [('Lights', 0, 'Ana'), ('Till', 0, null), ('Lights', 720, 'Ana')],
    );
    expect(ticks.first.day, today);
    expect(ticks.first.checklistId, list.id);
    expect(ticks.first.doneAt.difference(now).inMinutes.abs(), lessThan(5));

    // A wrong tap can be taken back, by anyone.
    expect((await tick(list.id, isDone: false, by: venue.boss)).isOk, isTrue);
    expect((await load()).ticks, ticks.skip(1));
  });

  test('whoever is first has done it', () async {
    final list = await add('Opening');
    await tick(list.id);
    expect((await tick(list.id, by: venue.boss)).isOk, isTrue);
    expect((await load()).ticks.single.doneBy, 'Ana');
  });

  test('many taps at once count as one', () async {
    final list = await add('Opening');
    final heard = await listen();
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) ...[
        tick(list.id),
        tick(list.id, by: venue.boss),
      ],
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect((await load()).ticks, hasLength(1));
    expect(await heard(), [checklistsChangedEvent]);
  });

  test('a round is closed once the next one has begun everywhere', () async {
    final list = await add('Cleaning', times: schedule(every: 60));
    final old = now.subtract(const Duration(hours: 20));
    final refused = await tick(
      list.id,
      day: DateTime.utc(old.year, old.month, old.day),
      start: old.hour * 60,
    );
    expectCode(refused, .conflict);
  });

  test('only open rounds and tasks on the list can be ticked off', () async {
    final list = await add('Opening', times: schedule(every: 60));
    for (final refused in [
      await tick(list.id, start: 30),
      await tick(list.id, task: 'Windows'),
      await tick(list.id, day: today.subtract(const Duration(days: 4))),
      await tick(list.id, day: today.add(const Duration(days: 2))),
    ]) {
      expectCode(refused, .conflict);
      expect(refused.errorOrNull!.fieldErrors, {'round': 'closed'});
    }
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await tick(id), .notFound);
    }
    expect((await load()).ticks, isEmpty);
  });

  test('changing a list keeps what is done', () async {
    final list = await add('Opening');
    await tick(list.id);
    expect((await save('Start', id: list.id)).isOk, isTrue);
    final renamed = (await load()).checklists.single;
    expect(renamed.name, 'Start');
    expect(renamed.changedAt, list.changedAt);

    await save('Start', id: list.id, tasks: ['Windows', 'Lights']);
    final changed = await load();
    expect(changed.checklists.single.tasks, ['Windows', 'Lights']);
    expect(changed.checklists.single.changedAt.isAfter(list.changedAt), isTrue);
    expect(changed.ticks.single.task, 'Lights');

    final later = schedule(starts: '08:00', every: 60);
    await save(
      'Start',
      id: list.id,
      tasks: ['Windows', 'Lights'],
      times: later,
    );
    final moved = (await load()).checklists.single;
    expect(moved.schedule, later);
    expect(
      moved.changedAt.isAfter(changed.checklists.single.changedAt),
      isTrue,
    );
  });

  test('lists come in the order of the day', () async {
    await add('Closing', times: schedule(starts: '22:00'));
    await add('Žar', times: schedule(starts: '08:00'));
    await add('Zajtrk', times: schedule(starts: '08:00'));
    expect(
      [for (final list in (await load()).checklists) list.name],
      ['Zajtrk', 'Žar', 'Closing'],
    );
  });

  test('refuses a list without a name, or with bad tasks', () async {
    final bad = await save(' ', tasks: ['Lights', 'Lights']);
    expectCode(bad, .validationFailed);
    expect(bad.errorOrNull!.fieldErrors, {
      'name': 'invalid',
      'tasks': 'invalid',
    });
    final list = await add('Opening');
    await add('Closing');
    for (final id in [null, list.id]) {
      final taken = await save('Closing', id: id);
      expectCode(taken, .conflict);
      expect(taken.errorOrNull!.fieldErrors, {'name': 'taken'});
    }
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await save('Other', id: id), .notFound);
      expectCode(
        await venue.boss.call(deleteChecklist, ChecklistIdRequest(id)),
        .notFound,
      );
    }
    expect((await load()).checklists, hasLength(2));
  });

  test('takes the longest list', () async {
    final tasks = [
      for (var i = 0; i < maxChecklistTasks; i++)
        '$i'.padLeft(maxChecklistTaskLength, '🍺'),
    ];
    expect((await save('🍺' * 60, tasks: tasks)).isOk, isTrue);
    expect((await load()).checklists.single.tasks, tasks);
  });

  test('deleting a list takes what is done with it', () async {
    final list = await add('Opening');
    await tick(list.id);
    final deleted = await venue.boss.call(
      deleteChecklist,
      ChecklistIdRequest(list.id),
    );
    expect(deleted.isOk, isTrue);
    expect(await load(), ChecklistsDto(checklists: [], ticks: []));
    expect(await run('SELECT FROM checklist_ticks'), isEmpty);
  });

  test('a day can be looked up, until it is too old', () async {
    final list = await add('Opening');
    await run('''
INSERT INTO checklist_ticks (checklist_id, day, start_minute, task)
SELECT '${list.id}', '${today.toIso8601String()}'::date - ago, 0, 'Gone'
FROM unnest(ARRAY[30, 90, 91]) ago''');
    expect((await load()).ticks, isEmpty);
    Future<List<ChecklistTickDto>> on(int daysAgo) async =>
        (await venue.waiter.call(
          getChecklistDay,
          ChecklistDayRequest(today.subtract(Duration(days: daysAgo))),
        )).valueOrNull!.ticks;
    expect((await on(30)).single.task, 'Gone');
    expect(await on(29), isEmpty);
    await tick(list.id);
    expect(await on(0), hasLength(1));
    expect(await on(90), hasLength(1));
    expect(await on(91), isEmpty);
  });

  test('guests see nothing, and only admins change lists', () async {
    final list = await add('Opening');
    expectCode(await venue.guest.call(getChecklists, _none), .unauthorized);
    expectCode(
      await venue.guest.call(getChecklistDay, ChecklistDayRequest(today)),
      .unauthorized,
    );
    expectCode(await tick(list.id, by: venue.guest), .unauthorized);
    for (final (who, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      expectCode(await save('Other', by: who), code);
      expectCode(
        await who.call(deleteChecklist, ChecklistIdRequest(list.id)),
        code,
      );
    }
    expect(await load(), ChecklistsDto(checklists: [list], ticks: []));
  });

  test('tells the staff at once, but only when something changed', () async {
    final list = await add('Opening');
    final heard = await listen();
    await tick(list.id);
    await tick(list.id);
    await tick(list.id, start: 30);
    await tick(list.id, isDone: false);
    await tick(list.id, isDone: false);
    await save('Closing', id: list.id);
    await save(' ', id: list.id);
    await venue.boss.call(deleteChecklist, ChecklistIdRequest(list.id));
    await venue.boss.call(deleteChecklist, ChecklistIdRequest(list.id));
    expect(await heard(), List.filled(4, checklistsChangedEvent));
  });

  test('bad rows are refused', () async {
    for (final values in [
      "' ', '{a}', '{1}', 0, 0, NULL",
      "'A', '{}', '{1}', 0, 0, NULL",
      "'A', '{NULL}', '{1}', 0, 0, NULL",
      "'A', '{a}', '{}', 0, 0, NULL",
      "'A', '{a}', '{8}', 0, 0, NULL",
      "'A', '{a}', '{NULL}', 0, 0, NULL",
      "'A', '{a}', '{1}', 1440, 0, NULL",
      "'A', '{a}', '{1}', 0, -1, NULL",
      "'A', '{a}', '{1}', 0, 0, 14",
    ]) {
      await expectLater(
        run(
          'INSERT INTO checklists '
          '(name, tasks, days, starts_at, ends_at, every_minutes) '
          'VALUES ($values)',
        ),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23514')),
        reason: values,
      );
    }
  });

  test('adding them keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0034') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> migrated(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    await (await migrated(old)).close();
    final pool = openDatabase(url);
    addTearDown(pool.close);
    await pool.execute(
      "INSERT INTO recipes (name, ingredients, steps) VALUES ('A', '{b}', '{}')",
    );
    final after = await migrated(Directory('migrations'));
    addTearDown(after.close);
    expect((await after.recipes.load()).recipes.single.name, 'A');
    final saved = await after.checklists.save(
      SaveChecklistRequest(
        id: null,
        name: 'Opening',
        tasks: const ['Lights'],
        schedule: schedule(),
      ),
    );
    expect(saved.isOk, isTrue);
    expect((await after.checklists.load()).checklists, hasLength(1));
  });
}
