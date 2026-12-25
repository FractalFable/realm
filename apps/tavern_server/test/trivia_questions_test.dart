import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'old_menu.dart';

LocalizedText _text(String en) => LocalizedText({'en': en, 'sl': '$en (sl)'});

SaveTriviaQuestionRequest _question(String text, {String? id}) =>
    SaveTriviaQuestionRequest(
      id: id,
      text: _text(text),
      answers: [_text('No'), _text('Yes "1"'), _text('Maybe')],
      correct: 1,
    );

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<TavernDatabase> open(String url, {Directory? migrations}) async =>
      (await TavernDatabase.open(
        {'DATABASE_URL': url},
        defaultMigrations: migrations ?? Directory('migrations'),
        defaultAuthMigrations: Directory(
          '../../packages/realm_auth/migrations',
        ),
      ))!;

  late TriviaQuestionRepository questions;
  late Pool<void> pool;
  setUp(() async {
    final url = postgres.url(await postgres.createDatabase());
    final database = await open(url);
    questions = database.triviaQuestions;
    pool = openDatabase(url);
    addTearDown(() async {
      await pool.close();
      await database.close();
    });
  });

  Future<void> addQuestions(int count) async {
    for (var i = 1; i <= count; i++) {
      expect((await questions.save(_question('Is it $i?'))).isOk, isTrue);
    }
  }

  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);

  test('questions come back as they were saved, the newest first', () async {
    await addQuestions(2);
    final [second, first] = (await questions.load()).questions;
    expect(first.text, _text('Is it 1?'));
    expect(second.answers, _question('x').answers);
    expect(second.correct, 1);

    await questions.save(_question('Is it 3?', id: first.id));
    expect((await questions.load()).questions.last.text, _text('Is it 3?'));
    expect((await questions.delete(first.id)).isOk, isTrue);
    expect((await questions.load()).questions, [second]);
    for (final id in [first.id, 'x']) {
      expectCode(await questions.save(_question('?', id: id)), .notFound);
      expectCode(await questions.delete(id), .notFound);
    }
  });

  test('has room for only so many, also at the same moment', () async {
    await pool.execute('''
INSERT INTO trivia_questions (question, answers, correct)
SELECT '{"en": "x"}', '[{"en": "a"}, {"en": "b"}]', 0
FROM generate_series(2, $maxTriviaQuestions)''');
    final results = await [
      for (var i = 0; i < 4; i++) questions.save(_question('$i')),
    ].wait;
    expect(results.where((r) => r.isOk), hasLength(1));
    expect(
      results.map((r) => r.errorOrNull?.code).nonNulls,
      everyElement(ApiErrorCode.conflict),
    );
  });

  test('the database refuses bad questions', () async {
    for (final values in [
      "'{}', '[{\"en\": \"a\"}, {\"en\": \"b\"}]', 0",
      "'{\"en\": \"x\"}', '[{\"en\": \"a\"}]', 0",
      "'{\"en\": \"x\"}', '{\"en\": \"a\"}', 0",
      "'{\"en\": \"x\"}', '[1, 2, 3, 4, 5]', 0",
      "'{\"en\": \"x\"}', '[{\"en\": \"a\"}, {\"en\": \"b\"}]', 2",
      "'{\"en\": \"x\"}', '[{\"en\": \"a\"}, {\"en\": \"b\"}]', -1",
    ]) {
      await expectLater(
        pool.execute(
          'INSERT INTO trivia_questions (question, answers, correct) '
          'VALUES ($values)',
        ),
        throwsA(anything),
        reason: values,
      );
    }
  });

  test('adding the quiz keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    final files = Directory('migrations').listSync().whereType<File>();
    String name(File file) => file.uri.pathSegments.last;
    final added = files
        .map(name)
        .singleWhere(RegExp(r'^\d+_trivia\.sql$').hasMatch);
    for (final file in files) {
      if (name(file).compareTo(added) < 0) {
        file.copySync('${old.path}/${name(file)}');
      }
    }
    final before = await open(url, migrations: old);
    final menu = await insertOldMenu(url);
    await before.close();

    final after = await open(url);
    addTearDown(after.close);
    expect(await after.menu.load(), menu);
    expect((await after.triviaQuestions.load()).questions, isEmpty);
  });
}
