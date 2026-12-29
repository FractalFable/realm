import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_core/src/markdown_reader.dart';
import 'package:test/test.dart';

void main() {
  const notes = {'Plan': 'p', 'Shop': 's', 'a/b c.md': 'abc'};
  ({List<NoteBlock> blocks, Set<String> tags}) read(
    String text, {
    String title = 'T',
  }) {
    final read = readMarkdown(
      text,
      title: title,
      find: (path, {required isRelative}) => switch (notes[path]) {
        final id? => (id: id, title: path),
        null => null,
      },
    );
    // An id that is there twice would stop the whole import.
    expect(
      {for (final block in read.blocks) block.id}.length,
      read.blocks.length,
    );
    return read;
  }

  List<Object?> blocks(String text, {String title = 'T'}) => [
    for (final block in read(text, title: title).blocks)
      switch (block) {
        RichTextBlock(:final text, :final style, :final checked) => [
          style.name,
          text,
          ?checked,
        ],
        NoteLinkBlock(:final targetNoteId, :final alias) => [
          '->$targetNoteId',
          ?alias,
        ],
        _ => fail('$block'),
      },
  ];

  test('reads every part of a text', () {
    expect(
      blocks('''

# T

## One ##
First *line*
second line

- a
- b
  - c

| x | y |
|---|---|

#### Deep
- [ ] Buy soil
* [x] Water
  the plants

  each day
\t- [ ] with rain
1. [X] Never
- [1] Smith

> quoted
>more

```dart
# no heading
[[Plan]] #no
```
~~~
```
~~~
End'''),
      [
        ['heading1', 'One'],
        [
          'paragraph',
          '''
First *line*
second line

- a
- b
  - c

| x | y |
|---|---|''',
        ],
        ['heading3', 'Deep'],
        ['checklist', 'Buy soil', false],
        ['checklist', 'Water\nthe plants\n\neach day', true],
        ['checklist', 'with rain', false],
        ['checklist', 'Never', true],
        ['paragraph', '- [1] Smith'],
        ['quote', 'quoted\nmore'],
        ['code', '# no heading\n[[Plan]] #no'],
        ['code', '```'],
        ['paragraph', 'End'],
      ],
    );
  });

  test('takes away a first heading only if it is the title', () {
    expect(blocks('# Other\n## B\n### C\n#### D'), [
      ['heading1', 'Other'],
      ['heading2', 'B'],
      ['heading3', 'C'],
      ['heading3', 'D'],
    ]);
    expect(blocks('#  a   <b>\n# X', title: 'a <b>'), [
      ['heading1', 'X'],
    ]);
    expect(blocks('#tag\n#\n####### seven'), [
      ['paragraph', '#tag\n####### seven'],
    ]);
    expect(blocks(' \r\n\r\n'), [
      ['paragraph', ''],
    ]);
  });

  test('a fence without an end, and one in a list', () {
    expect(blocks('```\na\n\n# b'), [
      ['code', 'a\n\n# b'],
    ]);
    const list =
        '- do this:\n    ```sh\n    # run it `<x>\n    ```\n- then that';
    expect(blocks(list), [
      ['paragraph', list],
    ]);
  });

  test('makes links of lines that are only a link', () {
    expect(
      blocks(r'''
[[Plan]]

- [[Plan|my plan]]
- [[Shop#Food]]
- [[Gone]]

[a \[b\]](a/b%20c.md)
[Shop](<Shop>)

See
[[Plan]]
for more'''),
      [
        ['->p'],
        ['->p', 'my plan'],
        ['->s', 'Shop > Food'],
        ['paragraph', '- [[Gone]]'],
        ['->abc', 'a [b]'],
        ['->s'],
        ['paragraph', 'See\n[[Plan]]\nfor more'],
      ],
    );
  });

  test('keeps a link as text if it says more than a note can', () {
    for (final text in ['[a](Plan#b)', '[a](Plan "b")', '[[Plan#b|a]]']) {
      expect(blocks(text), [
        ['paragraph', text],
        ['->p'],
      ]);
    }
  });

  test('adds a link for each note that a text names, once', () {
    expect(
      blocks(
        'Read [[Plan]], [it](Plan), and ![[Shop|x]].\n\n'
        '|[[a/b c.md\\|x]]|\n\n'
        '`[[Gone]]` [x](https://example.com/Plan) [y](Gone.md) [z](100%) [z](%FF)',
      ).skip(1),
      [
        ['->p'],
        ['->s'],
        ['->abc'],
      ],
    );
    expect(blocks(r'Not `[[Plan]]` or \[[Plan]]').length, 1);
  });

  test('finds tags in the text, as Obsidian does', () {
    expect(
      read(
        '#garden (#to-do/2027) #čebulice, #2027 a#b #y2k.\n'
        '# Heading #h\n- [ ] #task\n> #quote\n\n`#code` \\#not '
        'https://example.com/#part\n```\n#include\n```',
      ).tags,
      {'garden', 'to-do/2027', 'čebulice', 'y2k', 'h', 'task', 'quote'},
    );
  });

  test('reads the top of a file, and keeps what it does not know', () {
    final top = readFrontMatter(r'''
---
title: "My \"plan\": 2"
Tags:
  - "#garden"
  - 'it''s'
created: 2026-01-02T03:04:05Z
updated: 2026-01-03
aliases: [a, b]
status: done # really
cssclasses:
  - wide
---
Body
---
''');
    expect(top.title, 'My "plan": 2');
    expect(top.tags, ['garden', "it's"]);
    expect(top.created, DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(
      top.rest,
      'aliases: [a, b]\nstatus: done # really\ncssclasses:\n  - wide',
    );
    expect(top.body, 'Body\n---');
    for (final (line, tags) in [
      ('tags: ["a b","c"]', ['a b', 'c']),
      ('tags: [a b, "c", #d]', ['a b', 'c', 'd']),
      ('tags: a, b c', ['a', 'b c']),
      ('tag: a b', ['a', 'b']),
      ('tags:', <String>[]),
      ('tags: []', <String>[]),
    ]) {
      expect(readFrontMatter('---\n$line\n---').tags, tags, reason: line);
    }
    for (final line in [
      'created: soon',
      'title: |\n  a\n  b',
      'tags:\n  a: b',
    ]) {
      final top = readFrontMatter('---\n$line\n---\nx');
      expect(
        (top.rest, top.title, top.created, top.body),
        (line, null, null, 'x'),
      );
    }
    for (final text in ['---\na: b', 'a\n---\nb: c\n---', '', '---']) {
      final top = readFrontMatter(text);
      expect((top.body, top.rest), (text, ''));
    }
  });

  test('a long line takes no minutes', () {
    for (final part in [
      '[',
      '[[a',
      '![](',
      '` ',
      '#a',
      '(',
      r'\',
      '[a](b(',
      '[[a|',
    ]) {
      expect(blocks(part * 20000), isNotEmpty);
    }
    final room = ' ' * 300000;
    for (final line in [
      '# a${room}b',
      '- [ ]${room}b',
      '[a](b${room}c',
      '>$room',
      '${'~' * 300000}`',
      '#$room\u2028',
      '- [ ]$room\u2028',
    ]) {
      expect(blocks(line), isNotEmpty);
    }
    expect(readFrontMatter('---\na$room: b${room}c\n---\n').title, isNull);
    expect(readFrontMatter('---\ntitle: b${room}c\n---\n').title, isNotNull);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
