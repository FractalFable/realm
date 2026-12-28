import 'dart:convert';
import 'dart:typed_data';

import 'note_block.dart';
import 'note_document.dart';
import 'search_text.dart';
import 'zip.dart';

/// The file in an export that has everything, also what Markdown cannot say.
const exportDataName = 'grimoire-notes.json';

/// All [notes] as one ZIP file, not encrypted: each as a Markdown file that
/// other apps can open, and [exportDataName] with all of them as they are.
Uint8List exportNotes(List<NoteDocument> notes, {required DateTime time}) {
  final names = exportNames(notes);
  final titles = {for (final note in notes) note.id: note.title};
  return zipTexts({
    for (final note in notes)
      names[note.id]!: noteToMarkdown(note, names, titles),
    exportDataName: const JsonEncoder.withIndent('  ').convert({
      'format': 'grimoire-notes',
      'version': 1,
      'exportedAt': time.toUtc().toIso8601String(),
      'notes': [for (final note in notes) note.toJson()],
    }),
  }, time: time);
}

/// Names that Windows keeps for itself, whatever comes after the dot.
final _reserved = RegExp(
  r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
  caseSensitive: false,
);

/// A file name for each of [notes], by id. It comes from the title, works on
/// every system, and is there only once.
Map<String, String> exportNames(List<NoteDocument> notes) {
  final taken = <String>{exportDataName};
  final names = <String, String>{};
  for (final note in notes) {
    final clean = note.title
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp('^[. ]+'), '');
    // Some systems allow only 255 bytes.
    final short = String.fromCharCodes(clean.runes.take(60))
        .replaceAll(RegExp(r'[. ]+$'), '');
    final base = short.isEmpty
        ? 'Untitled'
        : _reserved.hasMatch(short)
        ? '_$short'
        : short;
    var name = '$base.md';
    // Windows and macOS see no difference between a and A, and macOS none
    // between the two ways to write é.
    for (var n = 2; !taken.add(foldForSearch(name)); n++) {
      name = '$base $n.md';
    }
    names[note.id] = name;
  }
  return names;
}

/// [note] as Markdown. A link leads to the file that [names] has for its note,
/// and shows what [titles] has for it, unless it has a text of its own.
String noteToMarkdown(
  NoteDocument note,
  Map<String, String> names,
  Map<String, String> titles,
) {
  final out = StringBuffer()
    ..writeln('---')
    // JSON texts and lists are also YAML.
    ..writeln('title: ${jsonEncode(note.title)}')
    ..writeln('created: ${note.createdAt.toIso8601String()}')
    ..writeln('updated: ${note.updatedAt.toIso8601String()}');
  if (note.tags.isNotEmpty) {
    out.writeln('tags: ${jsonEncode(note.tags.toList()..sort())}');
  }
  out
    ..writeln('---')
    ..writeln()
    ..writeln('# ${_text(_oneLine(note.title))}');
  var wasTask = false;
  for (final block in note.blocks) {
    final text = _block(block, names, titles);
    if (text.isEmpty) {
      continue;
    }
    final isTask = block is RichTextBlock && block.style == .checklist;
    if (!(isTask && wasTask)) {
      out.writeln(); // Tasks stay together as one list.
    }
    out.writeln(text);
    wasTask = isTask;
  }
  return '$out';
}

String _block(
  NoteBlock block,
  Map<String, String> names,
  Map<String, String> titles,
) => switch (block) {
  RichTextBlock(:final text) when text.trim().isEmpty => '',
  RichTextBlock(:final text, :final style, :final checked) => switch (style) {
    // The title is the only one of the first level.
    .heading1 => '## ${_text(_oneLine(text))}',
    .heading2 => '### ${_text(_oneLine(text))}',
    .heading3 => '#### ${_text(_oneLine(text))}',
    .quote => [
      for (final line in _text(text).split('\n')) '> $line',
    ].join('\n'),
    .code => _fence(text),
    .checklist =>
      '- [${checked ?? false ? 'x' : ' '}] ${_text(text).replaceAll('\n', '\n  ')}',
    .paragraph => _text(text),
  },
  NoteLinkBlock(:final targetNoteId, :final alias) =>
    switch (names[targetNoteId]) {
      final name? => _link(
        alias ?? titles[targetNoteId] ?? name,
        _encodePath(name),
      ),
      null when alias != null => _text(alias),
      null => '(a link to a note that is not here)',
    },
  WebEmbedBlock(:final url, :final title) => _link(title ?? '$url', '$url'),
  ScriptBlock(:final title, :final source) => [
    if (title != null) _text(title),
    _fence(source, 'js'),
  ].join('\n\n'),
  A2uiBlock(:final prompt, :final cachedSurfaceJson) => [
    if (prompt != null) _text(prompt),
    if (cachedSurfaceJson != null)
      _fence(
        const JsonEncoder.withIndent('  ').convert(cachedSurfaceJson),
        'json',
      ),
  ].join('\n\n'),
};

/// Code within a line or a sign that is already escaped, which both stay. Then
/// what needs escaping: other backticks, which would make code of what comes
/// after them, a `<` that starts HTML, and `~~~`, which opens a block of code.
final _special = RegExp(
  r'((?<!`)(`+)(?!`)[^\n]*?(?<!`)\2(?!`)|\\[^\n])'
  r'|`|<(?=[a-z/!?])|(?=~~~)(?<=^[ \t]*)',
  multiLine: true,
  caseSensitive: false,
);

/// [text] as it was typed, but so that it cannot hide what comes after it. The
/// other signs of Markdown stay, because many people type them on purpose.
String _text(String text) => text
    .replaceAll(RegExp(r'\r\n?'), '\n')
    .replaceAllMapped(_special, (match) => match[1] ?? '\\${match[0]}');

String _oneLine(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// A space or a bracket would end the address of the link too early.
String _encodePath(String name) =>
    Uri.encodeComponent(name).replaceAll('(', '%28').replaceAll(')', '%29');

String _link(String label, String address) {
  final text = _oneLine(label)
      .replaceAllMapped(RegExp(r'[\[\]\\<]'), (match) => '\\${match[0]}');
  return '[$text](${address.replaceAll('(', '%28').replaceAll(')', '%29')})';
}

/// Code between more backticks than it has itself.
String _fence(String code, [String language = '']) {
  var longest = 2;
  for (final match in RegExp('`+').allMatches(code)) {
    final length = match.end - match.start;
    longest = length > longest ? length : longest;
  }
  final fence = '`' * (longest + 1);
  return '$fence$language\n$code\n$fence';
}
