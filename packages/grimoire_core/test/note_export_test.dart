import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_core/src/note_export.dart';
import 'package:grimoire_core/src/zip.dart';
import 'package:test/test.dart';

void main() {
  final time = DateTime.utc(2026, 12, 28, 9, 30, 10);
  NoteDocument note(
    String id,
    String title, [
    List<NoteBlock> blocks = const [],
  ]) => NoteDocument(
    id: id,
    title: title,
    blocks: blocks,
    createdAt: time,
    updatedAt: time,
  );

  test('writes every kind of block as Markdown', () {
    final full = note('a', 'My "plan"', [
      RichTextBlock(id: '1', text: 'Big', style: .heading1),
      RichTextBlock(id: '2', text: 'Some text\nin two lines'),
      RichTextBlock(id: '3', text: ''),
      RichTextBlock(id: '4', text: 'Buy soil', style: .checklist),
      RichTextBlock(
        id: '5',
        text: 'Water\nthe plants',
        style: .checklist,
        checked: true,
      ),
      RichTextBlock(id: '6', text: 'One\nTwo', style: .quote),
      RichTextBlock(id: '7', text: 'a ```b``` c', style: .code),
      NoteLinkBlock(id: '8', targetNoteId: 'b'),
      NoteLinkBlock(id: '9', targetNoteId: 'b', alias: 'See [this]'),
      NoteLinkBlock(id: '10', targetNoteId: 'gone'),
      WebEmbedBlock(
        id: '11',
        url: Uri(scheme: 'https', host: 'example.com', path: '/a(b)'),
      ),
      ScriptBlock(id: '12', title: 'Count', source: 'return 1;'),
      A2uiBlock(id: '13', surfaceId: 's', prompt: 'Draw'),
    ]);
    final notes = [full, note('b', 'Shopping (food)?')];
    expect(
      noteToMarkdown(full, exportNames(notes), {'b': 'Shopping (food)?'}),
      r'''
---
title: "My \"plan\""
created: 2026-12-28T09:30:10.000Z
updated: 2026-12-28T09:30:10.000Z
---

# My "plan"

## Big

Some text
in two lines

- [ ] Buy soil
- [x] Water
  the plants

> One
> Two

````
a ```b``` c
````

[Shopping (food)?](Shopping%20%28food%29.md)

[See \[this\]](Shopping%20%28food%29.md)

(a link to a note that is not here)

[https://example.com/a(b)](https://example.com/a%28b%29)

Count

```js
return 1;
```

Draw
''',
    );
    final tagged = NoteDocument(
      id: 'c',
      title: 'T',
      tags: const {'b', 'a'},
      createdAt: time,
      updatedAt: time,
    );
    expect(
      noteToMarkdown(tagged, const {}, const {}),
      contains('\ntags: ["a","b"]\n'),
    );
  });

  test('text hides nothing that comes after it', () {
    String lines(RichTextStyle style, String text) => noteToMarkdown(
      note('a', 'T', [RichTextBlock(id: '1', text: text, style: style)]),
      const {},
      const {},
    ).split('# T\n\n').last;
    expect(
      lines(.paragraph, 'List<String> <!-- 1 < 2\n```dart\n  ~~~\n*x* `a`'),
      '${r'List\<String> \<!-- 1 < 2'}\n${r'\`\`\`dart'}\n${r'  \~~~'}\n*x* `a`\n',
    );
    const kept = r'a `List<String>` ``b`<i>`` \<b> \\ ```c<d>```';
    expect(lines(.paragraph, kept), '$kept\n');
    expect(
      lines(.paragraph, r'\\<b> `open <i>'),
      r'\\\<b> \`open \<i>'
      '\n',
    );
    // Markdown looks for the second backtick on the next line too.
    expect(
      lines(.paragraph, 'a ` b\n`<style>` c ` d'),
      '${r'a \` b'}\n${r'`<style>` c \` d'}\n',
    );
    final long = '${' ' * 50000}${'` ' * 5000}${'<b' * 5000}x';
    expect(lines(.paragraph, long), endsWith('x\n')); // Not for minutes.
    expect(lines(.paragraph, '`a\r\r<style>`'), '\\`a\n\n\\<style>\\`\n');
    expect(lines(.quote, '```\n<b>'), '${r'> \`\`\`'}\n${r'> \<b>'}\n');
    expect(lines(.checklist, 'a\n```'), '- [ ] a\n${r'  \`\`\`'}\n');
    expect(lines(.heading1, '<b>'), '${r'## \<b>'}\n');
    expect(lines(.code, 'a<b>'), '```\na<b>\n```\n');
  });

  test('gives each note a file name that works everywhere', () {
    final titles = [
      ...['Plan', 'plan', 'Plan 2', r'a/b\c:d', '...', '../up', 'CON'],
      ...['nul.txt', 'Ends with. ', 'x' * 300, '🍅' * 100, 'Čebulice 日本'],
      ...['grimoire-notes.json', 'Caf\u00e9', 'cafe\u0301'],
    ];
    final names = exportNames([
      for (final (index, title) in titles.indexed) note('$index', title),
    ]);
    expect(names.values, [
      ...['Plan.md', 'plan 2.md', 'Plan 2 2.md', 'a b c d.md', 'Untitled.md'],
      ...['up.md', '_CON.md', '_nul.txt.md', 'Ends with.md'],
      ...['${'x' * 60}.md', '${'🍅' * 60}.md', 'Čebulice 日本.md'],
      ...['grimoire-notes.json.md', 'Caf\u00e9.md', 'cafe\u0301 2.md'],
    ]);
    expect(
      names.values.map((name) => utf8.encode(name).length),
      everyElement(lessThan(256)),
    );
  });

  test('the checksum is that of ZIP', () {
    expect(crc32(ascii.encode('123456789')), 0xcbf43926);
    expect(crc32(const []), 0);
  });

  test('another program reads the file, with everything in it', () async {
    final notes = [
      note('a', 'Čebulice', [RichTextBlock(id: '1', text: 'Jeseni 🍅')]),
      note('b', 'Empty'),
    ];
    final folder = Directory.systemTemp.createTempSync('export');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/notes.zip')
      ..writeAsBytesSync(exportNotes(notes, time: time));
    const script =
        'import json, sys, zipfile\n'
        'z = zipfile.ZipFile(sys.argv[1])\n'
        'assert z.testzip() is None\n'
        'print(json.dumps({i.filename: [i.date_time, '
        'z.read(i).decode()] for i in z.infolist()}))';
    final result = await Process.run('python3', [
      '-I',
      '-c',
      script,
      file.path,
    ]);
    expect(result.stderr, isEmpty);
    final found = jsonDecode(result.stdout as String) as Map<String, Object?>;
    expect(found.keys, ['Čebulice.md', 'Empty.md', exportDataName]);
    final [date, text] = found['Čebulice.md']! as List<Object?>;
    expect(date, [2026, 12, 28, 9, 30, 10]);
    expect(text, contains('Jeseni 🍅'));
    final [_, data] = found[exportDataName]! as List<Object?>;
    final json = jsonDecode(data! as String) as Map<String, Object?>;
    expect([
      for (final item in json['notes']! as List<Object?>)
        NoteDocument.fromJson(item! as Map<String, Object?>),
    ], notes);
  });

  test('no notes make an empty list, and still a file', () {
    final bytes = exportNotes(const [], time: time);
    expect(Uint8List.sublistView(bytes, 0, 2), ascii.encode('PK'));
  });
}
