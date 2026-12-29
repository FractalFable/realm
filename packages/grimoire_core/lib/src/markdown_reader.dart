import 'dart:convert';

import 'note_block.dart';

/// What the lines between `---` at the top of a Markdown file say.
typedef FrontMatter = ({
  String? title,
  List<String> tags,
  DateTime? created,

  /// The lines that a note has no place for, as they are.
  String rest,

  /// The text of the file after them.
  String body,
});

final _key = RegExp(r'^([^\s:#-][^:]*):(?:[ \t]+(.*))?$', dotAll: true);

/// Reads the top of a Markdown file. It takes the kinds of YAML that apps for
/// notes write, and leaves everything else in `rest`.
FrontMatter readFrontMatter(String text) {
  final lines = const LineSplitter().convert(text);
  final end = lines.indexWhere(
    (line) => line.trimRight() == '---' || line.trimRight() == '...',
    1,
  );
  if (lines.isEmpty || lines.first.trimRight() != '---' || end < 0) {
    return (title: null, tags: const [], created: null, rest: '', body: text);
  }
  String? title;
  DateTime? created;
  final tags = <String>[];
  final rest = <String>[];
  for (var at = 1; at < end;) {
    final start = at++;
    // A list, or a long text, goes on below its name.
    while (at < end && !_key.hasMatch(lines[at])) {
      at++;
    }
    final match = _key.firstMatch(lines[start]);
    final value = match?[2]?.trim() ?? '';
    final below = [
      for (final line in lines.sublist(start + 1, at))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final isRead = switch (match?[1]?.trimRight().toLowerCase()) {
      'title' when below.isEmpty && !value.startsWith(RegExp('[|>]')) => () {
        title = _scalar(value);
        return true;
      }(),
      'tags' || 'tag' when below.every((line) => line.startsWith('-')) => () {
        tags.addAll(
          below.isEmpty
              ? _list(value)
              : below.map((line) => _scalar(line.substring(1))),
        );
        return true;
      }(),
      'created' when below.isEmpty =>
        (created = DateTime.tryParse(_scalar(value))) != null,
      // Every save sets this anew.
      'updated' when below.isEmpty => DateTime.tryParse(_scalar(value)) != null,
      _ => false,
    };
    if (!isRead) {
      rest.addAll(lines.sublist(start, at));
    }
  }
  return (
    title: title,
    tags: [
      for (final tag in tags)
        if (tag.replaceFirst(RegExp(r'^#+\s*'), '').trim() case final tag
            when tag.isNotEmpty)
          tag,
    ],
    created: created,
    rest: rest.join('\n').trim(),
    body: lines.sublist(end + 1).join('\n'),
  );
}

String _scalar(String raw) {
  final value = raw.trim();
  if (value.startsWith('"')) {
    try {
      return jsonDecode(value) as String;
    } on FormatException {
      return value.replaceAll('"', '');
    }
  }
  if (value.length > 1 && value.startsWith("'") && value.endsWith("'")) {
    return value.substring(1, value.length - 1).replaceAll("''", "'");
  }
  return value
      .replaceFirst(RegExp(r'(?<=^|\s)#\s.*$', dotAll: true), '')
      .trimRight();
}

Iterable<String> _list(String value) {
  if (value.startsWith('[') && value.endsWith(']')) {
    try {
      return (jsonDecode(value) as List<Object?>).map((item) => '$item');
    } on FormatException {
      return value.substring(1, value.length - 1).split(',').map(_scalar);
    }
  }
  return _scalar(value).split(value.contains(',') ? ',' : RegExp(r'\s+'));
}

/// Returns the id and the title of the note that a link leads to, or `null` if
/// it leads to nothing that is here. [isRelative] says that [path] begins in
/// the folder of the file.
typedef FindNote = ({String id, String title})? Function(
  String path, {
  required bool isRelative,
});

// A line can have any other sign that ends a line, so the dot takes them all.
final _fence = RegExp(r'^([ \t]*)(`{3,}(?!`)|~{3,}(?!~))([^`]*)$');
final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*))?$', dotAll: true);
final _task = RegExp(
  r'^([ \t]*)(?:[-*+]|\d+[.)])[ \t]+\[([ xX])\](?:[ \t]+(.*))?$',
  dotAll: true,
);
final _quote = RegExp(r'^ {0,3}>[ \t]?(.*)$', dotAll: true);
final _bullet = RegExp(r'^[ \t]*[-*+][ \t]+(?=\S)');

const _wikiPattern =
    r'!?\[\[(?<name>[^\[\]|#^\n]+)(?<part>[#^][^\[\]|\n]*)?'
    r'(?:\|(?<alias>[^\[\]\n]*))?\]\]';
const _pathPattern = r'(?<path>[^\s<>()]+(?:\([^\s<>()]*\)[^\s<>()]*)*)';
const _linkPattern =
    r'!?\[(?<label>(?:\\.|[^\[\]\\\n])*)\]\(\s*'
    r'(?:<(?<spaced>[^<>\n]+)>|'
    '$_pathPattern'
    r')(?<hint>\s+"[^"\n]*")?\s*\)';
final _anyLink = RegExp('$_wikiPattern|$_linkPattern');
final _onlyLink = RegExp('^(?:$_wikiPattern|$_linkPattern)\$');

/// A tag within a text, as Obsidian has them. It needs more than digits.
final _tag = RegExp(
  r'(?<=^|[\s(])#(?=[\p{N}_/-]*[\p{L}\p{So}])([\p{L}\p{M}\p{N}\p{So}_/-]+)',
  unicode: true,
  multiLine: true,
);

const _codePattern = r'(?<!`)(?<ticks>`+)(?!`)[^\n]*?(?<!`)\k<ticks>(?!`)';

/// Code within a line, and signs that a backslash makes ordinary. The one before
/// the alias of a link in a table is not among them.
final _notText = RegExp('\\\\[^\\n|]|$_codePattern');

/// What `noteToMarkdown` puts a backslash before, but not within code.
final _escaped = RegExp(
  r'\\\\|(?<code>' + _codePattern + r')|\\(?<sign>[<`]|~(?=~~))',
);

String _unescape(String text) => text.replaceAllMapped(_escaped, (match) {
  final sign = (match as RegExpMatch).namedGroup('sign');
  return sign ?? match[0]!;
});

/// Turns the text of a Markdown file into the parts of a note.
///
/// A line that is only a link to another note becomes such a link. For links
/// within a text, which stay there as they are, one is added at the end: so
/// the other note knows of this one. Bold text, tables, and lists stay as they
/// were typed.
({List<NoteBlock> blocks, Set<String> tags}) readMarkdown(
  String body, {
  required String title,
  required FindNote find,
  String rest = '',
}) => _Reader(title, find).read(body, rest);

final class _Reader(final String _title, final FindNote _find) {
  final List<NoteBlock> _blocks = [];
  final Set<String> _tags = {};
  final List<String> _text = [];

  /// The notes that a text here has a link to.
  final Set<String> _mentioned = {};

  /// How many levels a heading moves up, because the title was one too.
  int _shift = 0;

  String get _nextId => 'b${_blocks.length + 1}';

  ({List<NoteBlock> blocks, Set<String> tags}) read(String body, String rest) {
    if (rest.isNotEmpty) {
      _blocks.add(RichTextBlock(id: _nextId, text: rest, style: .code));
    }
    final lines = body.replaceAll(RegExp(r'\r\n?'), '\n').split('\n');
    var at = 0;
    while (at < lines.length && lines[at].trim().isEmpty) {
      at++;
    }
    if (at < lines.length && _headingOf(lines[at]) == (1, _oneLine(_title))) {
      at++;
      _shift = 1;
    }
    while (at < lines.length) {
      at = _readAt(lines, at);
    }
    _closeText();
    final linked = {
      for (final block in _blocks)
        if (block is NoteLinkBlock) block.targetNoteId,
    };
    for (final id in _mentioned.difference(linked)) {
      _blocks.add(NoteLinkBlock(id: _nextId, targetNoteId: id));
    }
    if (_blocks.isEmpty) {
      // As in a new note, so that there is a place to write.
      _blocks.add(RichTextBlock(id: _nextId, text: ''));
    }
    return (blocks: _blocks, tags: _tags);
  }

  static String _oneLine(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ');

  static (int, String)? _headingOf(String line) {
    final match = _heading.firstMatch(line);
    if (match == null) {
      return null;
    }
    var text = (match[2] ?? '').trimRight();
    var end = text.length;
    while (end > 0 && text[end - 1] == '#') {
      end--;
    }
    // Signs at the end belong to the heading only after a space.
    if (end == 0 || text[end - 1] == ' ' || text[end - 1] == '\t') {
      text = text.substring(0, end);
    }
    return (match[1]!.length, _oneLine(_unescape(text)));
  }

  /// Reads what begins in line [at], and returns where the next part begins.
  int _readAt(List<String> lines, int at) {
    final line = lines[at];
    if (_fence.firstMatch(line) case final match?) {
      return _readFence(lines, at, match);
    }
    if (_headingOf(line) case (final level, final text)) {
      _learnFrom(line);
      if (text.isNotEmpty) {
        _add(text, switch (level - _shift) {
          <= 1 => .heading1,
          2 => .heading2,
          _ => .heading3,
        });
      }
      return at + 1;
    }
    if (_task.firstMatch(line) case final match?) {
      return _readTask(lines, at, match);
    }
    if (_quote.hasMatch(line)) {
      final quoted = <String>[];
      var next = at;
      while (next < lines.length) {
        final match = _quote.firstMatch(lines[next]);
        if (match == null) {
          break;
        }
        quoted.add(match[1]!);
        next++;
      }
      _addRead(quoted.join('\n'), .quote);
      return next;
    }
    if (_linkAt(lines, at) case final link?) {
      _closeText(); // First, because it takes an id too.
      _blocks.add(
        NoteLinkBlock(id: _nextId, targetNoteId: link.id, alias: link.alias),
      );
      return at + 1;
    }
    _text.add(line);
    return at + 1;
  }

  int _readFence(List<String> lines, int at, RegExpMatch match) {
    final indent = match[1]!;
    final mark = match[2]!;
    var end = at + 1;
    while (end < lines.length) {
      final line = lines[end].trim();
      if (line.length >= mark.length && line == mark[0] * line.length) {
        break;
      }
      end++;
    }
    final next = end < lines.length ? end + 1 : end;
    if (indent.contains('\t') || indent.length > 3) {
      // It belongs to an entry of a list, which stays as it is.
      _closeText(keeps: true);
      _text.addAll(lines.sublist(at, next));
      _closeText(keeps: true);
      return next;
    }
    final code = [
      for (final line in lines.sublist(at + 1, end))
        if (line.startsWith(indent))
          line.substring(indent.length)
        else
          line.trimLeft(),
    ].join('\n');
    if (code.trim().isNotEmpty) {
      _add(code, .code);
    }
    return next;
  }

  int _readTask(List<String> lines, int at, RegExpMatch match) {
    final indent = match[1]!.length;
    final text = [match[3] ?? ''];
    final blanks = <String>[];
    var next = at + 1;
    for (var i = next; i < lines.length; i++) {
      final line = lines[i];
      final content = line.trimLeft();
      if (content.isEmpty) {
        blanks.add('');
        continue;
      }
      if (line.length - content.length <= indent || _task.hasMatch(line)) {
        break;
      }
      text
        ..addAll(blanks)
        ..add(line.substring(indent).replaceFirst(RegExp(r'^(\t| {1,2})'), ''));
      blanks.clear();
      next = i + 1;
    }
    _addRead(text.join('\n').trimRight(), .checklist, checked: match[2] != ' ');
    return next;
  }

  /// The link that line [at] is, if it leads to a note that is here. In a
  /// paragraph it is a part of its text.
  ({String id, String? alias})? _linkAt(List<String> lines, int at) {
    final line = lines[at];
    final content = line.replaceFirst(_bullet, '').trim();
    bool standsAlone(int other) =>
        other < 0 ||
        other >= lines.length ||
        lines[other].trim().isEmpty ||
        _onlyLink.hasMatch(lines[other].trim());
    if (!_bullet.hasMatch(line) &&
        !(standsAlone(at - 1) && standsAlone(at + 1))) {
      return null;
    }
    final match = _onlyLink.firstMatch(content);
    if (match == null) {
      return null;
    }
    final target = _targetOf(match);
    // Such a link has no place for more than one of these.
    final hasMore =
        match.namedGroup('hint') != null ||
        (match.namedGroup('path') ?? match.namedGroup('spaced') ?? '').contains(
          '#',
        ) ||
        match.namedGroup('alias') != null && match.namedGroup('part') != null;
    if (target == null || hasMore) {
      return null;
    }
    final label = switch (match.namedGroup('name')) {
      null =>
        match
            .namedGroup('label')!
            .replaceAllMapped(RegExp(r'\\(.)'), (escaped) => escaped[1]!),
      final name => switch ((
        match.namedGroup('alias'),
        match.namedGroup('part'),
      )) {
        (final alias?, _) => alias,
        (null, final part?) =>
          '$name > ${part.replaceAll(RegExp('[#^]+'), ' ').trim()}',
        _ => '',
      },
    }.trim();
    return (
      id: target.id,
      alias: label.isEmpty || label == _oneLine(target.title) ? null : label,
    );
  }

  ({String id, String title})? _targetOf(RegExpMatch match) {
    if (match.namedGroup('name') case final name?) {
      // In a table, the line before the alias has a backslash.
      return _find(name.replaceFirst(RegExp(r'\\$'), ''), isRelative: false);
    }
    final path = match.namedGroup('spaced') ?? match.namedGroup('path')!;
    if (path.startsWith(RegExp('[a-z][a-z0-9+.-]*:', caseSensitive: false))) {
      return null;
    }
    final file = path.split('#').first;
    try {
      return _find(Uri.decodeComponent(file), isRelative: true);
      // What is no address may still be a name, such as "100%.md".
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return _find(file, isRelative: true);
    }
  }

  void _add(String text, RichTextStyle style, {bool? checked}) {
    _closeText();
    _blocks.add(
      RichTextBlock(id: _nextId, text: text, style: style, checked: checked),
    );
  }

  void _addRead(String text, RichTextStyle style, {bool? checked}) {
    _learnFrom(text);
    _add(_unescape(text), style, checked: checked);
  }

  /// Text that is done, but not yet a part: more may follow it.
  final List<String> _read = [];

  /// Makes a part of the lines so far. If it [keeps] them, more may follow, and
  /// what comes next is code if this is not, or the other way around.
  void _closeText({bool keeps = false}) {
    if (_text.isNotEmpty) {
      final text = _text.join('\n');
      _text.clear();
      if (_fence.hasMatch(text.split('\n').first)) {
        _read.add(text);
      } else {
        _learnFrom(text);
        _read.add(_unescape(text));
      }
    }
    if (keeps || _read.isEmpty) {
      return;
    }
    final text = _read
        .join('\n')
        .replaceFirst(RegExp(r'^(?:[ \t]*\n)+'), '')
        .trimRight();
    _read.clear();
    if (text.trim().isNotEmpty) {
      _blocks.add(RichTextBlock(id: _nextId, text: text));
    }
  }

  /// Finds the tags and the links in [text].
  void _learnFrom(String text) {
    final clear = text.replaceAllMapped(
      _notText,
      (match) => ' ' * match[0]!.length,
    );
    for (final match in _tag.allMatches(clear)) {
      _tags.add(match[1]!);
    }
    for (final match in _anyLink.allMatches(clear)) {
      if (_targetOf(match) case final target?) {
        _mentioned.add(target.id);
      }
    }
  }
}
