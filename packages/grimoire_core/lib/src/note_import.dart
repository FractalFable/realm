import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'blob_id.dart';
import 'markdown_reader.dart';
import 'note_block.dart';
import 'note_document.dart';
import 'note_export.dart';
import 'search_text.dart';
import 'unzip.dart';

/// The most bytes that a note may have before it is encrypted. The server takes
/// a little more, for what the encryption and later revisions add.
const maxNoteBytes = 1024 * 1024 - 1024;

/// The most notes that a vault can have, those in the trash included.
const maxNotes = 10000;

/// The most bytes of a file that has many notes in it.
const maxImportBytes = 200 * 1024 * 1024;

/// A file that the person has chosen to import.
@immutable
class const ImportFile({
  /// Its name, with the folders that lead to it if a whole folder was chosen.
  required final String path,

  /// What is in it, or `null` if it could not be read, or [canImport] says that
  /// nobody has to.
  required final Uint8List? bytes,

  /// When it was last changed, if that is known.
  final DateTime? modified,

  /// Whether it was not read because it is too large.
  final bool isTooLarge = false,
});

/// Why a file, or a note in it, is not in a [NoteImport].
enum ImportProblem {
  /// It is no text, damaged, or has a password.
  unreadable,

  /// It has more than a note may have.
  tooLong,

  /// It is the export of a newer version of this app.
  newerExport,

  /// Somebody has changed it since the export that it is in. The note is there
  /// as it was exported.
  changedAfterExport,
}

/// What [readImport] made of some files. Nothing of it is saved yet.
@immutable
class const NoteImport({
  /// The new notes, the last changed one first.
  required final List<NoteDocument> notes,

  /// How many were left out because the same note is here already.
  required final int alreadyHere,

  /// How many files are no notes, such as pictures.
  required final int otherFiles,

  /// What else is missing, by the name of the file or the title of the note.
  required final List<({String name, ImportProblem problem})> problems,
});

const _textEnds = ['.md', '.markdown', '.txt'];

bool _isText(String path) => _textEnds.any(path.toLowerCase().endsWith);

/// Whether the file at [path] can have notes in it.
bool canImport(String path) =>
    !_isHidden(path) &&
    (_isText(path) || ['.zip', '.json'].any(path.toLowerCase().endsWith));

/// Files that a system or an app keeps for itself, such as those of Obsidian.
bool _isHidden(String path) =>
    path.split('/').any((part) => _dot.hasMatch(part) || part == '__MACOSX');

/// More than one dot is a way up, or the name of a note.
final _dot = RegExp(r'^\.[^.]');

/// A copy of what macOS knows about a file, next to it.
final _systemCopy = RegExp(r'(^|/)(__MACOSX/|\._)');

/// Reads Markdown files, exports of this app, and ZIP files with either.
///
/// Each note gets a new id, because the server never takes back one that it had
/// before. Links between the files lead to the new notes, and a link by name can
/// also lead to one of [existing]. A note that is there with the same text is
/// left out, so nothing happens twice if somebody imports the same again.
///
/// Notes from Markdown files get [excludeFromCloudAi]; those of an export keep
/// what they had. What a script or a page may do is not taken from a file.
NoteImport readImport(
  Iterable<ImportFile> files, {
  required DateTime now,
  required bool excludeFromCloudAi,
  Iterable<NoteDocument> existing = const [],
}) => (_Import(
  now,
  existing.toList(),
  excludeFromCloudAi,
)..addAll(files)).finish();

typedef _Markdown = ({
  String path,
  String id,
  String title,
  FrontMatter top,
  DateTime? modified,
});

final class _Import(
  final DateTime _now,
  final List<NoteDocument> _existing,
  final bool _excludeFromCloudAi,
) {
  final List<_Markdown> _markdown = [];

  /// The notes of exports, with their old ids.
  final List<NoteDocument> _exported = [];

  /// The new ids of notes that had another one.
  final Map<String, String> _newIds = {};
  final List<({String name, ImportProblem problem})> _problems = [];
  int _otherFiles = 0;

  /// The notes of exports, by the files that they have there.
  final List<_Place> _exportedPlaces = [];

  /// How much may still be unpacked. A small file can hide a very large one.
  int _room = maxImportBytes;

  void _report(String name, ImportProblem problem) =>
      _problems.add((name: name, problem: problem));

  void addAll(Iterable<ImportFile> files) {
    // What an export has as data is not needed as Markdown too.
    final texts = <({ImportFile file, String text})>[];
    final exports = <String, String Function()>{};
    for (final file in files) {
      final name = file.path.toLowerCase();
      if (!canImport(file.path)) {
        // Nobody misses what an app or a system keeps for itself.
        if (!_isHidden(file.path) ||
            _isText(file.path) && !_systemCopy.hasMatch(file.path)) {
          _otherFiles++;
        }
        continue;
      }
      final bytes = file.bytes;
      if (bytes == null) {
        _report(file.path, file.isTooLarge ? .tooLong : .unreadable);
      } else if (name.endsWith('.zip')) {
        _addZip(file.path, bytes);
      } else if (_isText(name) && bytes.length > maxNoteBytes) {
        _report(file.path, .tooLong);
      } else if (_decode(bytes) case final text?) {
        if (!name.endsWith('.json')) {
          texts.add((file: file, text: text));
        } else if (_readExport(file.path, text) case final names?) {
          final folder = _folderOf(file.path);
          exports.addAll({
            for (final MapEntry(:key, :value) in names.entries)
              '$folder$key': value,
          });
        }
      } else {
        _report(file.path, .unreadable);
      }
    }
    for (final (:file, :text) in texts) {
      final path = file.path;
      switch (exports[path]) {
        case null:
          final top = readFrontMatter(text);
          _markdown.add((
            path: path,
            id: newBlobId(),
            title: switch (top.title?.trim()) {
              final title? when title.isNotEmpty => title,
              _ => _nameOf(path),
            },
            top: top,
            modified: file.modified,
          ));
        case final exported when exported() != text:
          _report(path, .changedAfterExport);
      }
    }
  }

  void _addZip(String path, Uint8List bytes) {
    try {
      final files = <ImportFile>[];
      for (final file in unzip(bytes)) {
        final name = '$path/${_straight(file.name)}';
        if (canImport(name) &&
            file.size > (_isText(name) ? maxNoteBytes : _room)) {
          _report(name, .tooLong);
          continue;
        }
        files.add(
          ImportFile(
            path: name,
            bytes: canImport(name) ? _unpack(file) : null,
            modified: file.modified,
          ),
        );
      }
      addAll(files);
    } on FormatException {
      _report(path, .unreadable);
    }
  }

  Uint8List? _unpack(ZippedFile file) {
    // One ZIP file in another could go on without an end.
    if (file.size > _room || file.name.toLowerCase().endsWith('.zip')) {
      return null;
    }
    _room -= file.size;
    try {
      return file.bytes();
    } on FormatException {
      return null;
    }
  }

  static String? _decode(Uint8List bytes) {
    try {
      final text = utf8.decode(bytes); // Without the mark at the start.
      return text.contains('\x00') ? null : text;
    } on FormatException {
      return null;
    }
  }

  /// Takes the notes of an export. Returns the Markdown that each file next to
  /// it has, or `null` if there is nothing to take.
  Map<String, String Function()>? _readExport(String path, String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      _report(path, .unreadable);
      return null;
    }
    if (json is! Map<String, Object?> || json['format'] != 'grimoire-notes') {
      _otherFiles++;
      return null;
    }
    final items = json['notes'];
    if (json['version'] != 1 || items is! List<Object?>) {
      _report(path, json['version'] == 1 ? .unreadable : .newerExport);
      return null;
    }
    final notes = <NoteDocument>[];
    final all = <NoteDocument>[];
    for (final (index, item) in items.indexed) {
      try {
        if (_isTooDeep(item)) {
          throw const FormatException('Too many parts within parts.');
        }
        final note = NoteDocument.fromJson(item! as Map<String, Object?>);
        jsonEncode(note.toJson()); // Not everything that can be read can be.
        notes.add(note);
        all.add(note);
        // Whatever is wrong with it, it is no note.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        final title = switch (item) {
          {'title': final String title} when title.trim().isNotEmpty => title,
          _ => null,
        };
        _report(title ?? path, .unreadable);
        if (title != null) {
          // Its file is still good, and counts for the names of the others.
          all.add(
            NoteDocument(
              id: 'damaged $index',
              title: title,
              createdAt: _now,
              updatedAt: _now,
            ),
          );
        }
      }
    }
    final names = exportNames(all);
    final titles = {for (final note in notes) note.id: note.title};
    for (final note in notes) {
      if (!_newIds.containsKey(note.id)) {
        final id = _newIds[note.id] = newBlobId();
        _exported.add(note);
        _exportedPlaces.add((
          path: '${_folderOf(path)}${names[note.id]}',
          id: id,
          title: note.title,
        ));
      }
    }
    return {
      for (final note in notes)
        names[note.id]!: () => noteToMarkdown(note, names, titles),
    };
  }

  /// Nothing that a person made has so many parts within parts.
  static bool _isTooDeep(Object? json, [int depth = 0]) =>
      depth > 100 ||
      switch (json) {
        final Map<String, Object?> map => map.values.any(
          (value) => _isTooDeep(value, depth + 1),
        ),
        final List<Object?> list => list.any(
          (value) => _isTooDeep(value, depth + 1),
        ),
        _ => false,
      };

  NoteImport finish() {
    final places = _Places([
      ..._exportedPlaces,
      for (final note in _markdown)
        (path: note.path, id: note.id, title: note.title),
    ], _existing);
    final tags = <String, String>{
      for (final note in _existing)
        for (final tag in note.tags) tag.toLowerCase(): tag,
    };
    // A tag that is there already keeps its spelling.
    Set<String> spelled(Iterable<String> all) => {
      for (final tag in all) tags.putIfAbsent(tag.toLowerCase(), () => tag),
    };
    final read = <({NoteDocument note, DateTime time})>[
      for (final note in _exported)
        (
          note: _withNewIds(note).copyWith(tags: spelled(note.tags)),
          time: note.updatedAt,
        ),
    ];
    for (final file in _markdown) {
      try {
        read.add((
          note: _noteOf(file, places, spelled),
          time: file.modified ?? _now,
        ));
        // One odd file must not stop a thousand others.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        _report(file.path, .unreadable);
      }
    }
    return _choose(read);
  }

  NoteDocument _noteOf(
    _Markdown file,
    _Places places,
    Set<String> Function(Iterable<String> tags) spelled,
  ) {
    final (:blocks, :tags) = readMarkdown(
      file.top.body,
      title: file.title,
      rest: file.top.rest,
      find: (path, {required isRelative}) {
        final found = places.find(
          path,
          from: isRelative || path.startsWith('.') ? _folderOf(file.path) : '',
        );
        return found?.id == file.id ? null : found;
      },
    );
    final written = file.top.created ?? file.modified ?? _now;
    // A clock can be wrong.
    final created = written.isAfter(_now) ? _now : written;
    return NoteDocument(
      id: file.id,
      title: file.title,
      blocks: blocks,
      tags: spelled([...file.top.tags, ...tags]),
      excludeFromCloudAi: _excludeFromCloudAi,
      createdAt: created,
      updatedAt: _now,
    );
  }

  NoteDocument _withNewIds(NoteDocument note) => NoteDocument(
    id: _newIds[note.id]!,
    title: note.title,
    blocks: _linkedBy(note.blocks, _newIds),
    tags: note.tags,
    excludeFromCloudAi: note.excludeFromCloudAi,
    createdAt: note.createdAt,
    updatedAt: note.updatedAt,
  );

  /// Leaves out what is there already, and what is too long.
  NoteImport _choose(List<({NoteDocument note, DateTime time})> read) {
    final short = _withoutTooLong(read);
    final titles = {
      for (final note in _existing) note.id: note.title,
      for (final (:note, time: _) in read) note.id: note.title,
    };
    final here = {for (final note in _existing) _textOf(note, titles): note.id};
    final sameAs = <String, String>{};
    final chosen = <({NoteDocument note, DateTime time})>[];
    for (final (:note, :time) in short) {
      if (here[_textOf(note, titles)] case final id?) {
        sameAs[note.id] = id;
      } else {
        chosen.add((note: note, time: time));
      }
    }
    chosen.sort((a, b) => b.time.compareTo(a.time));
    return NoteImport(
      notes: List.unmodifiable([
        for (final (:note, time: _) in chosen)
          note.copyWith(blocks: _linkedBy(note.blocks, sameAs)),
      ]),
      alreadyHere: sameAs.length,
      otherFiles: _otherFiles,
      problems: List.unmodifiable(_problems),
    );
  }

  /// Leaves out what is too long. A link to it becomes its name, because a link
  /// to nothing would not even say where it led.
  List<({NoteDocument note, DateTime time})> _withoutTooLong(
    List<({NoteDocument note, DateTime time})> read,
  ) {
    final tooLong = <String, String>{};
    for (final (:note, time: _) in read) {
      if (utf8.encode(jsonEncode(note.toJson())).length > maxNoteBytes) {
        _report(note.title, .tooLong);
        tooLong[note.id] = String.fromCharCodes(note.title.runes.take(100));
      }
    }
    if (tooLong.isEmpty) {
      return read;
    }
    // Again, because a name can be longer than the link was.
    return _withoutTooLong([
      for (final (:note, :time) in read)
        if (!tooLong.containsKey(note.id))
          (
            note: note.copyWith(
              blocks: [
                for (final block in note.blocks)
                  if (block
                      case NoteLinkBlock(
                        :final id,
                        :final alias,
                        :final targetNoteId,
                      )
                      when tooLong.containsKey(targetNoteId))
                    RichTextBlock(id: id, text: alias ?? tooLong[targetNoteId]!)
                  else
                    block,
              ],
            ),
            time: time,
          ),
    ]);
  }

  /// What a person reads in [note], to see whether two are the same.
  static String _textOf(NoteDocument note, Map<String, String> titles) =>
      jsonEncode([
        note.title,
        [for (final tag in note.tags) tag.toLowerCase()]..sort(),
        for (final block in _linkedBy(note.blocks, const {}))
          switch (block) {
            NoteLinkBlock(:final targetNoteId, :final alias) => [
              titles[targetNoteId],
              alias,
            ],
            _ => block.toJson()..remove('id'),
          },
      ]);

  /// [blocks] with links to the notes that have [ids] now, and without what
  /// somebody has once allowed them to do.
  static List<NoteBlock> _linkedBy(
    List<NoteBlock> blocks,
    Map<String, String> ids,
  ) => [
    for (final block in blocks)
      switch (block) {
        NoteLinkBlock() => NoteLinkBlock(
          id: block.id,
          targetNoteId: ids[block.targetNoteId] ?? block.targetNoteId,
          alias: block.alias,
          targetBlockId: block.targetBlockId,
        ),
        WebEmbedBlock() => WebEmbedBlock(
          id: block.id,
          url: block.url,
          title: block.title,
        ),
        ScriptBlock() => ScriptBlock(
          id: block.id,
          source: block.source,
          language: block.language,
          title: block.title,
        ),
        RichTextBlock() || A2uiBlock() => block,
      },
  ];
}

String _folderOf(String path) => path.substring(0, path.lastIndexOf('/') + 1);

/// The name of a file without its folder and its end.
String _nameOf(String path) {
  final name = _withoutEnd(path.split('/').last).trim();
  return name.isEmpty ? 'Untitled' : name;
}

String _withoutEnd(String path) {
  final lower = path.toLowerCase();
  for (final end in _textEnds) {
    if (lower.endsWith(end)) {
      return path.substring(0, path.length - end.length);
    }
  }
  return path;
}

typedef _Place = ({String path, String id, String title});

/// Finds the note that a link means.
final class _Places {
  _Places(List<_Place> files, List<NoteDocument> existing) {
    for (final (:path, :id, :title) in files) {
      final place = (path: _withoutEnd(path), id: id, title: title);
      (_files[_key(place.path)] ??= []).add(place);
      _byTitle.putIfAbsent(foldForSearch(title), () => place);
    }
    for (final NoteDocument(:id, :title) in existing) {
      _byTitle.putIfAbsent(
        foldForSearch(title),
        () => (path: title, id: id, title: title),
      );
    }
  }

  final Map<String, List<_Place>> _files = {};

  /// The notes of the files, and then those that are here already. A link by
  /// title has to mean the same one when the same files come again.
  final Map<String, _Place> _byTitle = {};

  static String _key(String path) => foldForSearch(path.split('/').last);

  /// The note at [link]. If several fit, it is the one that a person means most
  /// likely: at just this place as seen [from] a folder, written just like this,
  /// and in as few folders as possible.
  ({String id, String title})? find(String link, {required String from}) {
    final path = _withoutEnd(link.replaceAll(r'\', '/').trim());
    final exact = foldForSearch(_straight('$from$path'));
    // Without the way up, it still names the end of a place.
    final asked = _straight(path);
    if (asked.isEmpty) {
      return null;
    }
    final end = '/${foldForSearch(asked)}';
    _Place? best;
    var bestScore = 0;
    for (final place in _files[_key(asked)] ?? const <_Place>[]) {
      final folded = '/${foldForSearch(place.path)}';
      if (!folded.endsWith(end)) {
        continue;
      }
      final score =
          (folded == '/$exact' ? 20000 : 0) +
          ('/${place.path}'.endsWith('/$asked') ? 10000 : 0) -
          place.path.split('/').length;
      if (best == null || score > bestScore) {
        best = place;
        bestScore = score;
      }
    }
    best ??= asked.contains('/') ? null : _byTitle[foldForSearch(asked)];
    return best == null ? null : (id: best.id, title: best.title);
  }
}

/// [path] without `.` and `..`.
String _straight(String path) {
  final parts = <String>[];
  for (final part in path.split('/')) {
    if (part == '..') {
      if (parts.isNotEmpty) {
        parts.removeLast();
      }
    } else if (part.isNotEmpty && part != '.') {
      parts.add(part);
    }
  }
  return parts.join('/');
}
