import 'dart:convert';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_core/src/zip.dart';
import 'package:test/test.dart';

void main() {
  final time = DateTime.utc(2026, 12, 28, 9, 30, 10);
  final now = DateTime.utc(2026, 12, 29);
  ImportFile file(String path, String text, {DateTime? modified}) =>
      ImportFile(path: path, bytes: utf8.encode(text), modified: modified);
  NoteImport read(
    List<ImportFile> files, {
    List<NoteDocument> existing = const [],
    bool excludeFromCloudAi = true,
  }) => readImport(
    files,
    now: now,
    excludeFromCloudAi: excludeFromCloudAi,
    existing: existing,
  );
  NoteDocument note(
    String title, {
    String? id,
    List<NoteBlock> blocks = const [],
    Set<String> tags = const {},
    bool excludeFromCloudAi = false,
  }) => NoteDocument(
    id: id ?? newBlobId(),
    title: title,
    blocks: blocks,
    tags: tags,
    excludeFromCloudAi: excludeFromCloudAi,
    createdAt: time,
    updatedAt: time,
    revision: 7,
  );
  final overview = newBlobId();
  final script = newBlobId();
  final exported = [
    note(
      'Overview',
      id: overview,
      tags: const {'Garden'},
      excludeFromCloudAi: true,
      blocks: [
        RichTextBlock(id: 'x1', text: 'One'),
        RichTextBlock(id: 'x2', text: 'Two'),
        NoteLinkBlock(id: 'x3', targetNoteId: script, targetBlockId: 'y1'),
        WebEmbedBlock(
          id: 'x4',
          url: Uri(scheme: 'https', host: 'example.com'),
          allowInteractive: true,
        ),
      ],
    ),
    note(
      'Script',
      id: script,
      blocks: [
        ScriptBlock(
          id: 'y1',
          source: 'return 1;',
          grantedPermissions: const {.network},
        ),
        NoteLinkBlock(id: 'y2', targetNoteId: overview),
      ],
    ),
  ];
  final zip = ImportFile(
    path: 'notes.zip',
    bytes: exportNotes(exported, time: time),
  );

  test('an export comes back as it was, with new ids and no permissions', () {
    final import = read([zip]);
    expect(import.problems, isEmpty);
    expect((import.alreadyHere, import.otherFiles), (0, 0));
    final [first, second] = import.notes;
    final ids = {first.id, second.id};
    expect(ids.every(isBlobId), isTrue);
    expect(ids.intersection({overview, script}), isEmpty);
    expect(
      first,
      exported[0].copyWith(
        id: first.id,
        revision: 0,
        blocks: [
          ...exported[0].blocks.take(2),
          NoteLinkBlock(id: 'x3', targetNoteId: second.id, targetBlockId: 'y1'),
          WebEmbedBlock(
            id: 'x4',
            url: Uri(scheme: 'https', host: 'example.com'),
          ),
        ],
      ),
    );
    expect(second.excludeFromCloudAi, isFalse);
    expect((second.blocks.first as ScriptBlock).grantedPermissions, isEmpty);
    expect(second.linkedNoteIds, {first.id});
  });

  test('what is here already stays, and is not added again', () {
    final all = read([zip], existing: exported);
    expect(all.notes, isEmpty);
    expect(all.alreadyHere, 2);
    final once = read([zip]);
    expect(read([zip], existing: once.notes).alreadyHere, 2);

    // One of them has another text by now. Both are kept.
    final changed = exported[0].copyWith(
      blocks: [RichTextBlock(id: 'x1', text: 'New')],
    );
    final some = read([zip], existing: [changed, exported[1]]);
    expect(some.alreadyHere, 1);
    expect(some.notes.single.id, isNot(overview));
    expect(some.notes.single.linkedNoteIds, {script});
    final markdown = [file('A.md', 'See [[B]] #x'), file('B.md', '')];
    final first = read(markdown);
    expect(read(markdown, existing: first.notes).notes, isEmpty);
  });

  test('an export that was unpacked, and changed', () {
    final names = {
      for (final note in ['Overview', 'Script']) note: '$note.md',
    };
    final data = jsonEncode({
      'format': 'grimoire-notes',
      'version': 1,
      'notes': [
        for (final note in exported) note.toJson(),
        {'title': 'Broken'},
      ],
    });
    final import = read([
      file('out/Overview.md', 'I wrote this later'),
      file('out/More.md', '[[Script]]'),
      file('out/$exportDataName', data),
      file('elsewhere/${names['Script']}', 'Another one'),
    ]);
    expect(import.notes.map((note) => note.title).toSet(), {
      ...['Overview', 'Script', 'More'],
    });
    expect(import.notes, hasLength(4));
    expect(import.problems, [
      (name: 'Broken', problem: ImportProblem.unreadable),
      (name: 'out/Overview.md', problem: ImportProblem.changedAfterExport),
    ]);
  });

  test('a damaged note does not take the files of the others', () {
    final plans = [note('Plan'), note('Plan')];
    final names = ['Plan.md', 'Plan 2.md'];
    final zip = utf8.decode(
      exportNotes(plans, time: time),
      allowMalformed: true,
    );
    final data = jsonEncode({
      'format': 'grimoire-notes',
      'version': 1,
      'notes': [
        {...plans[0].toJson(), 'createdAt': 'x'},
        plans[1].toJson(),
      ],
    });
    expect(zip, contains(names[1]));
    final second = zip.substring(
      zip.lastIndexOf('---\ntitle', zip.indexOf(exportDataName)),
      zip.indexOf('PK', zip.lastIndexOf('---\ntitle')),
    );
    final import = read([
      file(exportDataName, data),
      file(names[0], '# Plan\nthe good copy'),
      file(names[1], second),
    ]);
    expect(import.problems, [
      (name: 'Plan', problem: ImportProblem.unreadable),
    ]);
    expect(import.notes, hasLength(2));
    // A number that JSON can read, and not write.
    final wild = data
        .replaceFirst('"x"', '"2026-01-01T00:00:00Z"')
        .replaceFirst(
          '"blocks":[]',
          '"blocks":[{"type":"a2ui","id":"a","surfaceId":"s",'
              '"cachedSurfaceJson":{"a":1e999}}]',
        );
    expect(read([file(exportDataName, wild)]).notes, hasLength(1));
    final deep = wild.replaceFirst('1e999', '${'[' * 5000}${']' * 5000}');
    expect(read([file(exportDataName, deep)]).notes, hasLength(1));
  });

  test('a link by title, or to an exported note, stays the same later', () {
    final files = [
      zip,
      file('A.md', '[[Beta]]\n\n[[script]]'),
      file('B.md', '---\ntitle: Beta\n---\n'),
    ];
    final import = read(files);
    final a = import.notes.firstWhere((note) => note.title == 'A');
    expect(a.linkedNoteIds, hasLength(2));
    final again = read(files, existing: import.notes);
    expect((again.notes.length, again.alreadyHere), (0, 4));
  });

  test('a ZIP file with odd names, and more in it than fits', () {
    final import = read([
      ImportFile(
        path: 'z.zip',
        bytes: zipTexts({
          './a.md': 'x',
          '...ideas.md': 'x',
          '.trash/b.md': 'x',
          '__MACOSX/a.md': 'x',
          '._a.md': 'x',
          '.obsidian/app.json': '{}',
          'long.md': 'a' * (maxNoteBytes + 1),
        }, time: time),
      ),
    ]);
    expect({for (final note in import.notes) note.title}, {'a', '...ideas'});
    expect(import.otherFiles, 1);
    expect(import.problems, [
      (name: 'z.zip/long.md', problem: ImportProblem.tooLong),
    ]);
  });

  test('a link to a note that is too long keeps its name', () {
    final import = read([
      file('Long.md', '\n' * (maxNoteBytes ~/ 2) + 'a' * (maxNoteBytes ~/ 2)),
      file('Barely.md', 'a' * (maxNoteBytes - 100)),
      file('A.md', '[[Barely]]'),
    ]);
    final a = import.notes.firstWhere((note) => note.title == 'A');
    expect(a.blocks, [RichTextBlock(id: 'b1', text: 'Barely')]);

    // The name makes the next one too long, and a third one links to that.
    final name = 'Long ${'n' * 90}';
    final chain = read([
      file('$name.md', 'a' * (maxNoteBytes - 100)),
      file('B.md', '[[$name]]\n\n${'a' * (maxNoteBytes - 370)}'),
      file('C.md', '[[B]]'),
    ]);
    expect(chain.problems, hasLength(2));
    expect(chain.notes.single.blocks, [RichTextBlock(id: 'b1', text: 'B')]);
  });

  test('reads a vault of Obsidian', () {
    final import = read(
      [
        file('Vault/.obsidian/app.json', '{}'),
        file('Vault/Home.md', '''
---
tags: [Moc]
---
# Home
- [[Garden plan]]
- [[Work/Log|the log]]
- [up](Garden/../Work/Log.md)

![[tomato.png]]
''', modified: DateTime.utc(2026, 3)),
        file(
          'Vault/Garden/Garden plan.md',
          'After [[Log]] and [[garden PLAN]]. #moc [x](../Home.md)',
          modified: DateTime.utc(2026, 4),
        ),
        file(
          'Vault/Garden/Log.md',
          '[a](Log.md) [[Čebulice]]',
          modified: DateTime.utc(2026, 5),
        ),
        file('Vault/Work/Log.md', '[a](../Garden/Log.md) [[Old]]'),
        file(
          'Vault/C\u030cebulice.md',
          '\ufeff---\ncreated: 2030-01-01\n---\nx',
        ),
        const ImportFile(path: 'Vault/tomato.png', bytes: null),
      ],
      existing: [
        note('Old', id: 'old'),
        note('Log', id: 'not-this'),
      ],
    );
    expect(import.problems, isEmpty);
    expect((import.notes.length, import.otherFiles), (5, 1));
    final byTitle = {for (final note in import.notes) note.title: note};
    final home = byTitle['Home']!;
    final plan = byTitle['Garden plan']!;
    final log = import.notes[2]; // The last changed one of the two.
    final otherLog = import.notes.firstWhere(
      (note) => note.title == 'Log' && note.id != log.id,
    );
    expect(home.tags, {'Moc'});
    expect(plan.tags, {'Moc'});
    expect(home.blocks, [
      NoteLinkBlock(id: 'b1', targetNoteId: plan.id),
      NoteLinkBlock(id: 'b2', targetNoteId: otherLog.id, alias: 'the log'),
      NoteLinkBlock(id: 'b3', targetNoteId: otherLog.id, alias: 'up'),
      RichTextBlock(id: 'b4', text: '![[tomato.png]]'),
    ]);
    expect(plan.linkedNoteIds, {log.id, home.id});
    expect(plan.createdAt, DateTime.utc(2026, 4));
    expect(log.linkedNoteIds, {byTitle['C\u030cebulice']!.id});
    expect(otherLog.linkedNoteIds, {log.id, 'old'});
    // It says that it is from the future.
    expect(byTitle['C\u030cebulice']!.createdAt, now);
  });

  test('a link leads to the note that a person means', () {
    NoteDocument target(String link, {String from = 'V/a/From.md'}) {
      final import = read(
        [
          file(from, link),
          file('V/a/N.md', 'in a'),
          file('V/b/N.md', 'in b'),
          file('V/b/c/n.md', 'in c'),
          file('V/x/y/N.md', 'deep'),
        ],
        existing: [
          note('Old', id: 'old'),
          note('N', id: 'wrong'),
        ],
      );
      final from_ = import.notes.firstWhere((note) => note.title == 'From');
      final id = from_.linkedNoteIds.single;
      return import.notes.firstWhere(
        (note) => note.id == id,
        orElse: () => note(id),
      );
    }

    String textOf(NoteDocument note) =>
        (note.blocks.first as RichTextBlock).text;
    expect(textOf(target('[x](N.md)')), 'in a');
    expect(textOf(target('[x](../b/N.md)')), 'in b');
    expect(textOf(target('[x](b/N.md)')), 'in b');
    expect(textOf(target('[[b/N]]')), 'in b');
    expect(textOf(target('[[n]]')), 'in c');
    expect(textOf(target('[[y/n]]')), 'deep');
    expect(textOf(target('[[../b/N]]')), 'in b');
    expect(target('[[old]]').title, 'old');
  });

  test('says what is missing, and why', () {
    final long = 'a' * (maxNoteBytes - 100);
    final import = read([
      const ImportFile(path: 'gone.md', bytes: null),
      const ImportFile(path: 'huge.zip', bytes: null, isTooLarge: true),
      ImportFile(path: 'picture.md', bytes: Uint8List.fromList([0xff, 0xd8])),
      file('empty.zip', 'no zip'),
      file('long.md', '${'a' * maxNoteBytes}a'),
      file('Barely.md', long),
      file('other.json', '{"a": 1}'),
      file('broken.json', '{'),
      file('new.json', '{"format": "grimoire-notes", "version": 2}'),
      ImportFile(
        path: 'z.zip',
        bytes: zipTexts({'in.zip': 'x', 'In.md': 'text'}, time: time),
      ),
    ]);
    expect(import.notes.map((note) => note.title), ['In']);
    expect(import.otherFiles, 1);
    expect(
      {for (final (:name, :problem) in import.problems) name: problem},
      {
        'gone.md': ImportProblem.unreadable,
        'huge.zip': ImportProblem.tooLong,
        'picture.md': ImportProblem.unreadable,
        'empty.zip': ImportProblem.unreadable,
        'long.md': ImportProblem.tooLong,
        'Barely': ImportProblem.tooLong,
        'broken.json': ImportProblem.unreadable,
        'new.json': ImportProblem.newerExport,
        'z.zip/in.zip': ImportProblem.unreadable,
      },
    );
  });

  test('the rest of a new note', () {
    final import = read(
      [
        file(
          'a.md',
          '---\ntitle: Title\ntags: [garden, New]\n'
              'created: 2025-05-05T05:05:05Z\nstatus: x\n---\n# Title\n#new',
          modified: time,
        ),
        file('.md', 'no name', modified: time),
      ],
      existing: [
        note('Old', tags: const {'Garden'}),
      ],
      excludeFromCloudAi: false,
    );
    final first = import.notes.firstWhere((note) => note.title == 'Title');
    expect(first.tags, {'Garden', 'New'});
    expect(first.createdAt, DateTime.utc(2025, 5, 5, 5, 5, 5));
    expect(first.excludeFromCloudAi, isFalse);
    expect(first.blocks, [
      RichTextBlock(id: 'b1', text: 'status: x', style: .code),
      RichTextBlock(id: 'b2', text: '#new'),
    ]);
    expect(import.notes, hasLength(1)); // The other file is a hidden one.
  });

  test('Markdown of an export reads like the note, also without its data', () {
    final blocks = [
      RichTextBlock(id: 'b1', text: 'Big', style: .heading1),
      RichTextBlock(id: 'b2', text: 'List<String> `a<b>` ```x\n~~~\n\\ *y*'),
      RichTextBlock(id: 'b3', text: 'Small', style: .heading3),
      RichTextBlock(
        id: 'b4',
        text: 'Water\n\nthe <b>',
        style: .checklist,
        checked: true,
      ),
      RichTextBlock(id: 'b5', text: 'One\n\nTwo', style: .quote),
      RichTextBlock(id: 'b6', text: 'a ```b``` c', style: .code),
    ];
    final original = note('My <plan>?', blocks: blocks, tags: const {'a b'});
    final zip = exportNotes([original], time: time);
    // Its first file, up to the next one.
    final text = utf8.decode(zip, allowMalformed: true);
    final markdown = text.substring(
      text.indexOf('---'),
      text.indexOf('PK', text.indexOf('---')),
    );
    final read_ = read([file('any.md', markdown)]).notes.single;
    expect(read_.title, original.title);
    expect(read_.tags, original.tags);
    expect(read_.createdAt, original.createdAt);
    expect(read_.blocks, blocks);
  });
}
