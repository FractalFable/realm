import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';

import 'note_versions_cubit.dart';

/// Sealed UI state for [GrimoireWorkspaceCubit].
@immutable
sealed class GrimoireWorkspaceState {
  const GrimoireWorkspaceState();
}

/// Initial loading state while vault notes are fetched.
@immutable
final class GrimoireWorkspaceLoading extends GrimoireWorkspaceState {
  /// Creates a [GrimoireWorkspaceLoading] state.
  const GrimoireWorkspaceLoading();

  @override
  bool operator ==(Object other) => other is GrimoireWorkspaceLoading;

  @override
  int get hashCode => (GrimoireWorkspaceLoading).hashCode;
}

/// Where the last changes are.
enum NoteSaving {
  /// Everything is saved.
  saved,

  /// Something is about to be saved, or on its way.
  saving,

  /// Something waits on this device until the server can be reached.
  unsent,

  /// Something would be lost with this page.
  unstored,

  /// The server does not take a note, such as one that is too long.
  refused,
}

/// Unlocked interactive workspace state holding notes, GraphRAG hits, and
/// script execution outputs.
@immutable
final class GrimoireWorkspaceReady extends GrimoireWorkspaceState {
  /// Creates a [GrimoireWorkspaceReady] state.
  GrimoireWorkspaceReady({
    required List<NoteDocument> notes,
    required this.graph,
    required this.selectedNoteId,
    required this.searchQuery,
    required List<NoteSearchHit> searchHits,
    List<NoteDocument> trash = const [],
    Map<String, ScriptExecutionResult> scriptResults = const {},
    this.tagFilter = '',
    this.statusMessage,
    this.saving = .saved,
    this.unreadableCount = 0,
    this.isOffline = false,
  }) : notes = List.unmodifiable(notes),
       trash = List.unmodifiable(trash),
       searchHits = List.unmodifiable(searchHits),
       scriptResults = Map.unmodifiable(scriptResults);

  /// All notes that are not in the [trash].
  final List<NoteDocument> notes;

  /// The notes that the person deleted, the last one first. They can come back.
  /// Nothing else here knows them: neither the search nor the graph.
  final List<NoteDocument> trash;

  /// Derived bi-directional note graph.
  final NoteGraph graph;

  /// Identifier of the currently focused note.
  final String selectedNoteId;

  /// Current local search query string.
  final String searchQuery;

  /// The tag that a note needs to be in [searchHits], or empty for any.
  final String tagFilter;

  /// The notes that match [searchQuery] and [tagFilter], best first.
  final List<NoteSearchHit> searchHits;

  /// Latest execution output keyed by [ScriptBlock.id].
  final Map<String, ScriptExecutionResult> scriptResults;

  /// Optional transient status or conflict feedback message.
  final String? statusMessage;

  /// Where the last changes are.
  final NoteSaving saving;

  /// How many notes are in the vault, but cannot be read.
  final int unreadableCount;

  /// Whether these notes are only what this device had kept.
  final bool isOffline;

  /// Currently active [NoteDocument], or `null` when the vault has no notes.
  NoteDocument? get activeNote {
    if (notes.isEmpty) {
      return null;
    }
    for (final note in notes) {
      if (note.id == selectedNoteId) {
        return note;
      }
    }
    return notes.first;
  }

  /// Every tag of the vault once, in the order of the alphabet.
  List<String> get allTags {
    final tags = <String, String>{};
    for (final note in notes) {
      for (final tag in note.tags) {
        tags.putIfAbsent(tag.toLowerCase(), () => tag);
      }
    }
    return [for (final key in tags.keys.toList()..sort()) tags[key]!];
  }

  /// Note IDs containing a link to [activeNote].
  Set<String> get activeBacklinks {
    final current = activeNote;
    return current == null ? const {} : graph.backlinksFor(current.id);
  }

  /// 1-hop neighbor note IDs connected to [activeNote].
  Set<String> get activeNeighbors {
    final current = activeNote;
    return current == null ? const {} : graph.neighbors(current.id);
  }

  /// Returns a copy of this state with updated fields.
  GrimoireWorkspaceReady copyWith({
    List<NoteDocument>? notes,
    List<NoteDocument>? trash,
    NoteGraph? graph,
    String? selectedNoteId,
    String? searchQuery,
    String? tagFilter,
    List<NoteSearchHit>? searchHits,
    Map<String, ScriptExecutionResult>? scriptResults,
    String? statusMessage,
    bool clearStatusMessage = false,
    NoteSaving? saving,
    int? unreadableCount,
    bool? isOffline,
  }) => GrimoireWorkspaceReady(
    notes: notes ?? this.notes,
    trash: trash ?? this.trash,
    graph: graph ?? this.graph,
    selectedNoteId: selectedNoteId ?? this.selectedNoteId,
    searchQuery: searchQuery ?? this.searchQuery,
    tagFilter: tagFilter ?? this.tagFilter,
    searchHits: searchHits ?? this.searchHits,
    scriptResults: scriptResults ?? this.scriptResults,
    statusMessage: clearStatusMessage
        ? null
        : (statusMessage ?? this.statusMessage),
    saving: saving ?? this.saving,
    unreadableCount: unreadableCount ?? this.unreadableCount,
    isOffline: isOffline ?? this.isOffline,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! GrimoireWorkspaceReady ||
        other.selectedNoteId != selectedNoteId ||
        other.searchQuery != searchQuery ||
        other.tagFilter != tagFilter ||
        other.statusMessage != statusMessage ||
        other.saving != saving ||
        other.unreadableCount != unreadableCount ||
        other.isOffline != isOffline ||
        other.notes.length != notes.length ||
        other.trash.length != trash.length ||
        other.searchHits.length != searchHits.length ||
        other.scriptResults.length != scriptResults.length) {
      return false;
    }
    for (var i = 0; i < notes.length; i++) {
      if (notes[i] != other.notes[i]) {
        return false;
      }
    }
    for (var i = 0; i < trash.length; i++) {
      if (trash[i] != other.trash[i]) {
        return false;
      }
    }
    for (var i = 0; i < searchHits.length; i++) {
      if (searchHits[i] != other.searchHits[i]) {
        return false;
      }
    }
    for (final entry in scriptResults.entries) {
      if (other.scriptResults[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    GrimoireWorkspaceReady,
    Object.hashAll(notes),
    Object.hashAll(trash),
    selectedNoteId,
    searchQuery,
    tagFilter,
    Object.hashAll(searchHits),
    Object.hashAllUnordered([
      for (final e in scriptResults.entries) Object.hash(e.key, e.value),
    ]),
    statusMessage,
    saving,
    unreadableCount,
    isOffline,
  );
}

/// Failure state when loading from [LocalVaultStore] fails unexpectedly.
@immutable
final class GrimoireWorkspaceFailure extends GrimoireWorkspaceState {
  /// Creates a [GrimoireWorkspaceFailure] state.
  const GrimoireWorkspaceFailure({required this.message});

  /// Safe, user-facing failure reason.
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrimoireWorkspaceFailure && other.message == message;

  @override
  int get hashCode => Object.hash(GrimoireWorkspaceFailure, message);
}

/// Manages note loading, editing, local GraphRAG search, and script execution
/// for Grimoire.
///
/// A change is on the screen at once, and goes to the store when the person
/// stops typing for [saveDelay], or on [flush].
class GrimoireWorkspaceCubit extends Cubit<GrimoireWorkspaceState> {
  /// Creates a [GrimoireWorkspaceCubit].
  GrimoireWorkspaceCubit({
    required this._vaultStore,
    required this._scriptRuntime,
    this._searchIndex = const LocalNoteSearchIndex(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super(const GrimoireWorkspaceLoading());

  /// How long the person has to stop typing before a change is saved.
  static const saveDelay = Duration(seconds: 1);

  /// How long to wait before trying again what could not be sent.
  static const retryDelay = Duration(seconds: 10);

  final LocalVaultStore _vaultStore;
  final ScriptRuntime _scriptRuntime;
  final LocalNoteSearchIndex _searchIndex;
  final DateTime Function() _now;

  int _sessionEpoch = 0;

  /// Whether the notes on the screen are from before the connection was lost.
  /// The store may know newer ones already.
  bool _isOffline = false;

  /// The version of each note that the next change builds on.
  final Map<String, NoteDocument> _stored = {};

  /// Notes with changes that the store does not have yet.
  final Set<String> _changed = {};

  /// Those of [_changed] that come from [addNotes]. There may be thousands, so
  /// what the person types goes first.
  final Set<String> _importing = {};

  /// Imported notes that are saved, but not yet on the screen like that.
  final Set<String> _imported = {};
  void Function(int count)? _onImported;

  /// Notes that the server does not take as they are.
  final Set<String> _refused = {};

  /// Notes that the person wants gone. They are not saved meanwhile.
  final Set<String> _deleting = {};

  /// Goes up when a conflict of a note is found, and again when it is resolved.
  final Map<String, int> _conflicts = {};

  /// What a conflict made after this was closed, so no state has it.
  final Map<String, NoteDocument> _lateCopies = {};
  Timer? _saveTimer;
  Timer? _retryTimer;
  bool _isRetrying = false;
  Future<void>? _saving;
  Future<void>? _lastDelete;

  /// Loads all notes from the vault and emits [GrimoireWorkspaceReady].
  Future<void> load({String? selectNoteId}) async {
    final epoch = ++_sessionEpoch;
    emit(const GrimoireWorkspaceLoading());
    try {
      final notes = await _vaultStore.listNotes();
      _isOffline = _vaultStore.isOffline;
      if (isClosed || epoch != _sessionEpoch) {
        return;
      }
      _stored
        ..clear()
        ..addAll({for (final note in notes) note.id: note});
      _show(
        GrimoireWorkspaceReady(
          notes: const [],
          graph: NoteGraph(const []),
          selectedNoteId: selectNoteId ?? '',
          searchQuery: '',
          searchHits: const [],
        ),
        all: notes,
      );
      _retryLater();
    } on Exception catch (error) {
      if (!isClosed && epoch == _sessionEpoch) {
        emit(GrimoireWorkspaceFailure(message: error.toString()));
      }
    }
  }

  /// Emits [state] with everything that follows from its notes. If they have
  /// changed, [all] has those in the trash as well.
  void _show(GrimoireWorkspaceReady ready, {List<NoteDocument>? all}) {
    if (isClosed) {
      return;
    }
    var state = ready;
    if (all != null) {
      final notes = [
        for (final note in all)
          if (!note.isInTrash) note,
      ];
      state = state.copyWith(
        notes: notes,
        trash: [
          for (final note in all)
            if (note.isInTrash) note,
        ]..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!)),
        selectedNoteId: _resolveSelectedId(notes, state.selectedNoteId),
      );
    }
    // The last note with the tag may have lost it, or be gone.
    final tagFilter = state.allTags.firstWhere(
      (tag) => _isSameTag(tag, state.tagFilter),
      orElse: () => '',
    );
    final filtered = state.copyWith(tagFilter: tagFilter);
    emit(
      filtered.copyWith(
        graph: NoteGraph(state.notes),
        searchHits: _search(filtered),
        saving: _savingNow,
        unreadableCount: _vaultStore.unreadableCount,
        isOffline: _isOffline,
      ),
    );
  }

  /// Linked notes are left out: whoever looks for a word wants to see it.
  List<NoteSearchHit> _search(GrimoireWorkspaceReady state) =>
      _searchIndex.search(
        notes: state.notes,
        query: state.searchQuery,
        requiredTags: {if (state.tagFilter.isNotEmpty) state.tagFilter},
        graphDepth: 0,
        requireAllTerms: true,
      );

  NoteSaving get _savingNow => switch (_vaultStore) {
    _ when _saving != null || _changed.any((id) => !_importing.contains(id)) =>
      .saving,
    _ when _importing.isNotEmpty => .unstored,
    LocalVaultStore(:final unstoredNoteIds) when unstoredNoteIds.isNotEmpty =>
      .unstored,
    _ when _refused.isNotEmpty => .refused,
    LocalVaultStore(:final unsentNoteIds) when unsentNoteIds.isNotEmpty =>
      .unsent,
    _ => .saved,
  };

  /// A note, also if it is in the trash.
  NoteDocument? _note(String id) => switch (state) {
    final GrimoireWorkspaceReady ready => _allOf(
      ready,
    ).where((note) => note.id == id).firstOrNull,
    _ => null,
  };

  static List<NoteDocument> _allOf(GrimoireWorkspaceReady state) => [
    ...state.notes,
    ...state.trash,
  ];

  /// Selects the note identified by [noteId] when it exists in the vault.
  void selectNote(String noteId) {
    final current = state;
    if (current is! GrimoireWorkspaceReady) {
      return;
    }
    final note = _note(noteId);
    if (note == null || note.isInTrash) {
      emit(
        current.copyWith(
          statusMessage: note == null
              ? 'This note does not exist anymore.'
              : '"${note.title}" is in the trash.',
        ),
      );
      return;
    }
    emit(current.copyWith(selectedNoteId: noteId, clearStatusMessage: true));
  }

  /// Creates a new [NoteDocument], selects it, and saves it.
  Future<void> createNote({
    required String title,
    Set<String> tags = const {},
    bool excludeFromCloudAi = false,
  }) async {
    final current = state;
    if (current is! GrimoireWorkspaceReady) {
      return;
    }
    if (title.trim().isEmpty) {
      emit(current.copyWith(statusMessage: 'Note title must not be empty.'));
      return;
    }
    final now = _now().toUtc();
    final note = NoteDocument(
      // The server sees it, so it says nothing about the note.
      id: newBlobId(),
      title: title,
      createdAt: now,
      updatedAt: now,
      tags: tags,
      excludeFromCloudAi: excludeFromCloudAi,
      blocks: [RichTextBlock(id: 'b1', text: '')],
    );
    _changed.add(note.id);
    _show(
      current.copyWith(
        notes: [note, ...current.notes],
        selectedNoteId: note.id,
        // Or the list would not have the new note.
        tagFilter: '',
        clearStatusMessage: true,
      ),
    );
    await flush();
  }

  /// Renames the active note. Without a title, it is called [untitled].
  void setTitle(String title) => _edit(
    (note) => note.copyWith(title: title.trim().isEmpty ? untitled : title),
  );

  /// The title of a note that has none.
  static const untitled = 'Untitled';

  /// Lets cloud AI read the notes in [noteIds], or no longer.
  void setCloudAi(Set<String> noteIds, {required bool isAllowed}) =>
      _change(noteIds, (note) => note.copyWith(excludeFromCloudAi: !isAllowed));

  /// Appends [block] to the active note.
  void addBlock(NoteBlock block) =>
      _edit((note) => note.copyWith(blocks: [...note.blocks, block]));

  /// Replaces the matching block in the active note using [updatedBlock].
  void updateBlock(NoteBlock updatedBlock) => _edit(
    (note) => note.copyWith(
      blocks: [
        for (final block in note.blocks)
          if (block.id == updatedBlock.id) updatedBlock else block,
      ],
    ),
  );

  /// Removes the block identified by [blockId] from the active note.
  void deleteBlock(String blockId) => _edit(
    (note) => note.copyWith(
      blocks: [
        for (final block in note.blocks)
          if (block.id != blockId) block,
      ],
    ),
  );

  /// Moves the block [blockId] of the active note one place up or down.
  void moveBlock(String blockId, {required bool isUp}) => _edit((note) {
    final from = note.blocks.indexWhere((block) => block.id == blockId);
    final to = isUp ? from - 1 : from + 1;
    if (from < 0 || to < 0 || to >= note.blocks.length) {
      return note;
    }
    final blocks = [...note.blocks];
    blocks.insert(to, blocks.removeAt(from));
    return note.copyWith(blocks: blocks);
  });

  /// Appends a link to the note [targetId] to the note [noteId].
  ///
  /// This, [addTags], and [removeTag] change nothing and say so if [noteId] is
  /// not the active note anymore, such as after a conflict while the person was
  /// choosing.
  void addLink(String noteId, {required String targetId}) {
    if (_note(targetId)?.isInTrash ?? true) {
      _say('The link was not added, because its note is gone.');
      return;
    }
    _editOpened(
      noteId,
      (note) => note.copyWith(
        blocks: [
          ...note.blocks,
          NoteLinkBlock(id: nextBlockId(note, 'link'), targetNoteId: targetId),
        ],
      ),
    );
  }

  void _editOpened(
    String noteId,
    NoteDocument Function(NoteDocument note) change,
  ) {
    if (state case GrimoireWorkspaceReady(:final activeNote)
        when activeNote?.id == noteId) {
      _edit(change);
    } else {
      _say('Your last choice was not saved, because another note opened.');
    }
  }

  /// Shows [message] behind the one that is there, which may say why.
  void _say(String message) {
    if (state case final GrimoireWorkspaceReady ready when !isClosed) {
      emit(
        ready.copyWith(
          statusMessage: [?ready.statusMessage, message].join(' '),
        ),
      );
    }
  }

  /// Returns an id that no block of [note] has yet.
  static String nextBlockId(NoteDocument note, String prefix) {
    final existing = {for (final block in note.blocks) block.id};
    var index = note.blocks.length + 1;
    while (existing.contains('$prefix-$index')) {
      index++;
    }
    return '$prefix-$index';
  }

  /// Adds the tags in [text], which has commas between them, to the note
  /// [noteId]. A tag that the vault has already keeps its spelling.
  void addTags(String noteId, String text) => _editOpened(noteId, (note) {
    final known = switch (state) {
      final GrimoireWorkspaceReady ready => ready.allTags,
      _ => const <String>[],
    };
    final tags = {...note.tags};
    for (final tag in parseTags(text)) {
      if (!tags.any((other) => _isSameTag(other, tag))) {
        tags.add(
          known.firstWhere(
            (other) => _isSameTag(other, tag),
            orElse: () => tag,
          ),
        );
      }
    }
    return note.copyWith(tags: tags);
  });

  /// Takes [tag] away from the note [noteId].
  void removeTag(String noteId, String tag) => _editOpened(
    noteId,
    (note) => note.copyWith(tags: {...note.tags}..remove(tag)),
  );

  /// Returns the tags in [text], which has commas between them. People may
  /// write a `#` in front, as they see it on the screen.
  static List<String> parseTags(String text) => [
    for (final part in text.split(','))
      if (part
              .trim()
              .replaceFirst(RegExp(r'^#+\s*'), '')
              .replaceAll(RegExp(r'\s+'), ' ')
          case final tag when tag.isNotEmpty)
        tag,
  ];

  static bool _isSameTag(String a, String b) =>
      a.toLowerCase() == b.toLowerCase();

  /// Changes the active note.
  void _edit(NoteDocument Function(NoteDocument note) change) {
    if (state case GrimoireWorkspaceReady(:final activeNote?)) {
      _change({activeNote.id}, change);
    }
  }

  void _change(
    Set<String> noteIds,
    NoteDocument Function(NoteDocument note) change,
  ) {
    final current = state;
    if (current is! GrimoireWorkspaceReady) {
      return;
    }
    final changed = <String>{};
    final notes = [
      for (final note in current.notes)
        if (noteIds.contains(note.id)) change(note) else note,
    ];
    for (final (index, note) in current.notes.indexed) {
      if (notes[index] != note) {
        changed.add(note.id);
      }
    }
    if (changed.isEmpty) {
      return;
    }
    _changed.addAll(changed);
    _importing.removeAll(changed);
    // Search and backlinks follow once it is saved, not with every letter.
    emit(
      current.copyWith(notes: notes, saving: .saving, clearStatusMessage: true),
    );
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () => unawaited(flush()));
  }

  /// Saves what was changed, without waiting for a pause. It is done when the
  /// store has everything, or cannot take it now. Text of a note that is being
  /// deleted waits for that, in case it fails.
  Future<void> flush() => _run(_saveAll);

  /// The same, and also waits for a delete that is on its way. Use it before the
  /// vault is locked. Returns whether the server or this device has all text;
  /// if not, the rest is only on the page.
  Future<bool> finish() async {
    await flush();
    if (_lastDelete case final deleting?) {
      await deleting;
      await flush(); // What was typed meanwhile.
    }
    return _changed.isEmpty && _vaultStore.unstoredNoteIds.isEmpty;
  }

  /// Only one of these runs at a time. Each ends with [_saveAll], so whoever
  /// waits for it knows that what was typed meanwhile is saved as well.
  Future<void> _run(Future<void> Function() job) {
    _saveTimer?.cancel();
    return _saving ??= job().whenComplete(() {
      _saving = null;
      _retryLater();
      if (state case final GrimoireWorkspaceReady ready) {
        _show(
          ready,
          all: _imported.isEmpty
              ? null
              : [
                  for (final note in _allOf(ready))
                    _withSaved(
                      note,
                      // It may have been changed and saved once more by now.
                      _imported.contains(note.id) ? _stored[note.id] : null,
                    ),
                ],
        );
        _imported.clear();
      }
    });
  }

  Future<void> _saveAll() async {
    var isCutOff = false;
    while (true) {
      final waiting = _changed.where((id) => !_deleting.contains(id));
      final id =
          waiting.where((id) => !_importing.contains(id)).firstOrNull ??
          (isCutOff ? null : waiting.firstOrNull);
      if (id == null) {
        return;
      }
      final isImported = _importing.contains(id);
      _changed.remove(id);
      final note = _lateCopies.remove(id) ?? _note(id);
      if (note != null && !await _save(note)) {
        _changed.add(id);
        return;
      }
      // Each of the others would wait just as long for an answer, and the
      // device has no room for all of them. They wait here for the next try.
      isCutOff |=
          isImported &&
          _vaultStore.unsentNoteIds.contains(id) &&
          !_refused.contains(id);
    }
  }

  /// Returns whether the store has [note] now, or a copy of it.
  Future<bool> _save(NoteDocument note) async {
    final base = _stored[note.id];
    // The server has the text already, so nobody needs a copy of it.
    final isOnlyPermission =
        base != null &&
        note.hasSameTextAs(base) &&
        !_vaultStore.unsentNoteIds.contains(note.id);
    try {
      final saved = await _vaultStore.saveNote(
        base == null
            ? note
            : note.copyWith(revision: base.revision, updatedAt: base.updatedAt),
        expectedRevision: base?.revision,
      );
      _refused.remove(note.id);
      _follow(saved);
      return true;
    } on VaultRevisionConflictException catch (conflict) {
      _refused.remove(note.id);
      await _resolve(conflict, sent: note, isOnlyPermission: isOnlyPermission);
      return true;
    } on VaultUnavailableException catch (error) {
      if (!_vaultStore.unsentNoteIds.contains(note.id)) {
        return false;
      }
      error.canRetry ? _refused.remove(note.id) : _refused.add(note.id);
      if (await _vaultStore.getNote(note.id) case final kept?) {
        _follow(kept);
      }
      return true;
    } on Exception catch (error) {
      if (state case final GrimoireWorkspaceReady ready when !isClosed) {
        emit(ready.copyWith(statusMessage: error.toString()));
      }
      return false;
    }
  }

  /// Builds the next change on [saved], and leaves newer text as it is.
  void _follow(NoteDocument saved) {
    _stored[saved.id] = saved;
    if (_importing.remove(saved.id)) {
      // To show each of a thousand notes would take longer than to save it.
      _imported.add(saved.id);
      _onImported?.call(_imported.length);
      return;
    }
    if (state case final GrimoireWorkspaceReady ready) {
      _show(
        ready,
        all: [
          for (final note in _allOf(ready))
            _withSaved(note, note.id == saved.id ? saved : null),
        ],
      );
    }
  }

  static NoteDocument _withSaved(NoteDocument note, NoteDocument? saved) =>
      saved == null
      ? note
      : note.copyWith(revision: saved.revision, updatedAt: saved.updatedAt);

  /// Another device was faster. Its version takes the place of the note, and
  /// the person goes on in the copy that has their own text, [sent] and later.
  ///
  /// If the person has only changed whether cloud AI may read the note, there is
  /// no copy, and that change goes on top of the other version. In any case, a
  /// note that is closed on one of the two stays closed, with its copy: the
  /// person counts on that.
  Future<void> _resolve(
    VaultRevisionConflictException conflict, {
    NoteDocument? sent,
    bool isOnlyPermission = false,
    bool isDeleting = false,
  }) async {
    final id = conflict.noteId;
    _countConflict(id);
    var theirs = await _vaultStore.getNote(id);
    var mine = switch (conflict.copyId) {
      null => null,
      final copyId => await _vaultStore.getNote(copyId),
    };
    var isMerged = false;
    if (isOnlyPermission && theirs != null && mine != null) {
      try {
        await _vaultStore.deleteNote(mine.id, seen: mine);
        mine = null;
        isMerged = true;
      } on Exception {
        // Then there is a copy that nobody needs, which does no harm.
      }
    }
    final ready = state;
    if (ready is! GrimoireWorkspaceReady) {
      return;
    }
    final draft = _note(id);
    final wasChanged = _changed.remove(id);
    final isNewer =
        wasChanged &&
        !(isMerged && draft != null && draft.hasSameTextAs(sent!));
    final sentTitle = (sent ?? _stored[id])?.title;
    final wasClosed = _stored.remove(id)?.excludeFromCloudAi ?? false;
    if (theirs != null) {
      _stored[id] = theirs;
      final wanted = draft ?? sent ?? mine;
      final isClosed = wanted?.excludeFromCloudAi ?? false;
      final isOpenedHere =
          isMerged && !isNewer && wasClosed && wanted != null && !isClosed;
      if (isClosed != theirs.excludeFromCloudAi && (isClosed || isOpenedHere)) {
        theirs = theirs.copyWith(excludeFromCloudAi: isClosed);
        _changed.add(id);
        if (this.isClosed) {
          _lateCopies[id] = theirs;
        }
      }
    }
    if (mine != null) {
      _stored[mine.id] = mine;
    }
    if (isNewer && draft != null) {
      // Typed while the save was on its way.
      mine = NoteDocument(
        id: mine?.id ?? newBlobId(),
        title: mine != null && draft.title == sentTitle
            ? mine.title
            : theirs?.title == draft.title
            ? '${draft.title} (copy)'
            : draft.title,
        blocks: draft.blocks,
        tags: draft.tags,
        excludeFromCloudAi:
            draft.excludeFromCloudAi || (theirs?.excludeFromCloudAi ?? false),
        createdAt: draft.createdAt,
        updatedAt: mine?.updatedAt ?? draft.updatedAt,
        revision: mine?.revision ?? 0,
        deletedAt: draft.deletedAt,
      );
      _changed.add(mine.id);
      if (isClosed) {
        _lateCopies[mine.id] = mine;
      }
    }
    final title = theirs?.title ?? draft?.title ?? 'This note';
    _countConflict(id);
    _show(
      all: [
        ?mine,
        for (final note in _allOf(ready))
          if (note.id != id) note else ?theirs,
      ],
      ready.copyWith(
        selectedNoteId:
            ready.selectedNoteId == id && mine != null && !mine.isInTrash
            ? mine.id
            : ready.selectedNoteId,
        statusMessage: switch ((mine, theirs)) {
          (null, NoteDocument(isInTrash: true)) =>
            '"$title" was put in the trash on another device.',
          (null, null) => '"$title" was deleted on another device.',
          (null, _) when !isDeleting =>
            '"$title" was changed on another device, and now shows that text.',
          (null, _) =>
            '"$title" was changed on another device. Look at it again before '
                'you delete it.',
          (
            NoteDocument(isInTrash: true),
            null || NoteDocument(isInTrash: true),
          ) =>
            '"$title" was deleted on another device too.',
          (NoteDocument(isInTrash: true), _) =>
            '"$title" was changed on another device, so it is still here. '
                'The text that you deleted is in the trash.',
          (final mine?, NoteDocument(isInTrash: true)) =>
            '"$title" was put in the trash on another device. Your text is '
                'kept in "${mine.title}".',
          (final mine?, null) =>
            '"$title" was deleted on another device. Your text is kept in '
                '"${mine.title}".',
          (final mine?, _) =>
            '"$title" was changed on another device too, and now shows that '
                'text. Yours is in "${mine.title}".',
        },
      ),
    );
  }

  void _countConflict(String id) =>
      _conflicts.update(id, (count) => count + 1, ifAbsent: () => 1);

  void _retryLater() {
    if (isClosed ||
        _isRetrying ||
        !_isOffline && _changed.isEmpty && _vaultStore.unsentNoteIds.isEmpty ||
        (_retryTimer?.isActive ?? false)) {
      return;
    }
    _retryTimer = Timer(retryDelay, () {
      // One at a time, however long the server takes.
      _isRetrying = true;
      unawaited(
        _retry().whenComplete(() {
          _isRetrying = false;
          _retryLater();
        }),
      );
    });
  }

  Future<void> _retry() async {
    await flush();
    final waiting = _vaultStore.unsentNoteIds;
    if (!isClosed && waiting.isNotEmpty) {
      await _run(() async {
        await _sendUnsent(waiting);
        await _saveAll();
      });
    }
    if (!isClosed && _isOffline) {
      await refresh();
    }
  }

  Future<void> _sendUnsent(Set<String> waiting) async {
    try {
      for (final conflict in await _vaultStore.sendUnsent()) {
        await _resolve(conflict);
      }
    } on Exception {
      // The next try may work. Until then, the screen says that it waits.
    }
    for (final id in waiting) {
      if (await _vaultStore.getNote(id) case final note?) {
        _follow(note);
      }
    }
    _refused.removeWhere((id) => !_vaultStore.unsentNoteIds.contains(id));
  }

  /// Shows what other devices have changed. What was changed here stays.
  Future<void> refresh() async {
    if (state is! GrimoireWorkspaceReady) {
      return;
    }
    await flush();
    try {
      await _vaultStore.refresh();
      final notes = await _vaultStore.listNotes();
      final ready = state;
      if (isClosed || ready is! GrimoireWorkspaceReady || _saving != null) {
        return;
      }
      final merged = [
        for (final note in notes)
          if (_changed.contains(note.id)) ?_note(note.id) else note,
      ];
      for (final note in notes) {
        if (!_changed.contains(note.id)) {
          _stored[note.id] = note;
        }
      }
      _isOffline = false;
      _show(
        ready,
        all: [
          ...merged,
          // Deleted elsewhere while the person types here. Saving it tells.
          for (final note in _allOf(ready))
            if (_changed.contains(note.id) &&
                !merged.any((other) => other.id == note.id))
              note,
        ],
      );
    } on Exception {
      // Offline for a moment. What is here can still be read.
    }
  }

  /// Puts a note in the trash. That is a change like any other, so it also works
  /// without a connection, and reaches the other devices.
  Future<void> moveToTrash(String noteId) async {
    final note = _note(noteId);
    if (note != null && !note.isInTrash) {
      await _replace(note.movedToTrash(_now()));
    }
  }

  /// Whether a note is being deleted for good, which cannot be stopped.
  bool isDeleting(String noteId) => _deleting.contains(noteId);

  /// All notes that are not in the trash, as one ZIP file that is not encrypted.
  /// It has what is on the screen, also if that is not saved yet.
  ({String name, Uint8List bytes})? exportAll() {
    final ready = state;
    if (ready is! GrimoireWorkspaceReady || isClosed) {
      return null;
    }
    final now = _now().toLocal();
    final day = now.toIso8601String().split('T').first;
    return (
      name: 'grimoire-notes-$day.zip',
      bytes: exportNotes(ready.notes, time: now),
    );
  }

  /// Reads [files] as notes that are not here yet. [addNotes] saves them.
  NoteImport readFiles(
    List<ImportFile> files, {
    required bool excludeFromCloudAi,
  }) => readImport(
    files,
    now: _now(),
    excludeFromCloudAi: excludeFromCloudAi,
    existing: switch (state) {
      GrimoireWorkspaceReady(:final notes) => notes,
      _ => const [],
    },
  );

  /// How many more notes the vault can have.
  int get room => switch (state) {
    final GrimoireWorkspaceReady ready =>
      maxNotes - _allOf(ready).length - ready.unreadableCount,
    _ => 0,
  };

  /// Shows [notes] on top of the list, and saves them. [onSaved] gets how many
  /// are done. Returns how many the server does not have yet, which are sent
  /// later if this page stays open.
  Future<int> addNotes(
    List<NoteDocument> notes, {
    void Function(int count)? onSaved,
  }) async {
    final ready = state;
    if (ready is! GrimoireWorkspaceReady || isClosed) {
      return notes.length;
    }
    // The last one saved is the first one in the list, also the next time.
    final ids = [for (final note in notes.reversed) note.id];
    _importing.addAll(ids);
    _changed.addAll(ids);
    _onImported = onSaved;
    _show(
      ready.copyWith(clearStatusMessage: true),
      all: [...notes, ..._allOf(ready)],
    );
    await flush();
    _onImported = null;
    final unsent = _vaultStore.unsentNoteIds;
    return ids
        .where((id) => _changed.contains(id) || unsent.contains(id))
        .length;
  }

  /// Takes a note out of the trash, and selects it. It stays there if it is
  /// being deleted for good already.
  Future<void> restoreNote(String noteId) async {
    final note = _note(noteId);
    if (note != null && note.isInTrash && !isDeleting(noteId)) {
      await _replace(note.restored(), selects: true);
    }
  }

  /// The earlier versions of a note. Whoever asks for them closes them.
  NoteVersionsCubit versionsOf(String noteId) =>
      NoteVersionsCubit(_vaultStore, noteId);

  /// Gives a note the title, the text, and the tags that it had in [version].
  /// Returns whether it did. If not, nothing has changed, and a message says why.
  ///
  /// What the note has now becomes an earlier version first, so this can be
  /// undone too. Whether an assistant may read the note stays as it is.
  Future<bool> restoreVersion(NoteDocument version) async {
    final id = version.id;
    final conflicts = _conflicts[id];
    if (state case final GrimoireWorkspaceReady ready when !isClosed) {
      emit(ready.copyWith(clearStatusMessage: true)); // It is about before.
    }
    await flush();
    if (_conflicts[id] != conflicts) {
      return false; // It has another text now. The person was told.
    }
    final before = _note(id);
    final stored = _stored[id];
    if (before == null || before.isInTrash || stored == null) {
      return false; // It is gone, and the person was told.
    }
    if (_changed.contains(id) || _vaultStore.unsentNoteIds.contains(id)) {
      _say(
        'The earlier version was not restored, because the text that is there '
        'now is not saved yet.',
      );
      return false;
    }
    try {
      await _vaultStore.keepVersion(stored);
    } on Exception catch (error) {
      _say('The earlier version was not restored. $error');
      return false;
    }
    final now = _note(id);
    if (now != before) {
      _say('The earlier version was not restored. The note has just changed.');
      return false;
    }
    await _replace(
      before.copyWith(
        title: version.title,
        blocks: version.blocks,
        tags: version.tags,
      ),
    );
    // If another device was faster, the restored text is in a copy.
    return _conflicts[id] == conflicts;
  }

  /// Shows [changed] on top of the list, and saves it at once.
  Future<void> _replace(NoteDocument changed, {bool selects = false}) async {
    if (state case final GrimoireWorkspaceReady ready) {
      _changed.add(changed.id);
      _importing.remove(changed.id);
      _show(
        ready.copyWith(
          selectedNoteId: selects ? changed.id : null,
          clearStatusMessage: true,
        ),
        all: [
          changed,
          for (final note in _allOf(ready))
            if (note.id != changed.id) note,
        ],
      );
      await flush();
    }
  }

  /// Deletes those of [noteIds] for good that are in the trash. One that came
  /// back meanwhile, such as on another device, stays.
  Future<void> deleteForGood(Iterable<String> noteIds) async {
    for (final id in noteIds.toList()) {
      if (_note(id)?.isInTrash ?? false) {
        await deleteNote(id);
        if (_note(id) != null) {
          return; // The message says why, and the next one would replace it.
        }
      }
    }
  }

  /// Deletes a note for good.
  Future<void> deleteNote(String noteId) async {
    if (_deleting.add(noteId)) {
      final deleting = _lastDelete = _delete(noteId);
      await deleting;
      if (_lastDelete == deleting) {
        _lastDelete = null;
      }
    }
  }

  Future<void> _delete(String noteId) async {
    final conflicts = _conflicts[noteId];
    try {
      await _saving; // It may be on its way.
      if (_conflicts[noteId] != conflicts) {
        return; // It is not what the person saw. They have been told.
      }
      await _vaultStore.deleteNote(noteId, seen: _stored[noteId]);
      _changed.remove(noteId);
      _importing.remove(noteId);
      _refused.remove(noteId);
      _stored.remove(noteId);
      if (state case final GrimoireWorkspaceReady ready) {
        _show(
          ready.copyWith(clearStatusMessage: true),
          all: [
            for (final note in _allOf(ready))
              if (note.id != noteId) note,
          ],
        );
      }
    } on VaultRevisionConflictException catch (conflict) {
      await _resolve(conflict, isDeleting: true);
    } on Exception catch (error) {
      if (state case final GrimoireWorkspaceReady ready when !isClosed) {
        emit(ready.copyWith(statusMessage: 'The note is still here. $error'));
      }
    } finally {
      _deleting.remove(noteId);
      if (_changed.isNotEmpty) {
        await flush();
      }
    }
  }

  /// Shows the notes that have every word of [query]. Neither the words nor
  /// what they find leaves the memory of this page.
  void updateSearchQuery(String query) =>
      _searchAgain((state) => state.copyWith(searchQuery: query));

  /// Shows only the notes with [tag], or all if it is empty.
  void filterByTag(String tag) => _searchAgain(
    (state) => state.copyWith(
      // Notes may have it with other capital letters.
      tagFilter: state.allTags.firstWhere(
        (other) => _isSameTag(other, tag),
        orElse: () => '',
      ),
    ),
  );

  void _searchAgain(
    GrimoireWorkspaceReady Function(GrimoireWorkspaceReady state) change,
  ) {
    if (state case final GrimoireWorkspaceReady current) {
      final next = change(current);
      emit(next.copyWith(searchHits: _search(next), clearStatusMessage: true));
    }
  }

  /// Executes the [ScriptBlock] matching [blockId] using [approvedPermissions].
  Future<void> runScriptBlock(
    String blockId, {
    required Set<ScriptPermission> approvedPermissions,
  }) async {
    final current = state;
    if (current is! GrimoireWorkspaceReady) {
      return;
    }
    final active = current.activeNote;
    if (active == null) {
      return;
    }
    ScriptBlock? target;
    for (final block in active.blocks) {
      if (block is ScriptBlock && block.id == blockId) {
        target = block;
        break;
      }
    }
    if (target == null) {
      return;
    }

    final epoch = _sessionEpoch;
    final result = await _scriptRuntime.execute(
      target,
      ScriptExecutionContext(
        currentNote: active,
        allNotes: current.notes,
        approvedPermissions: approvedPermissions,
      ),
    );
    if (isClosed || epoch != _sessionEpoch) {
      return;
    }
    final latest = state;
    if (latest is! GrimoireWorkspaceReady) {
      return;
    }
    final nextResults = Map<String, ScriptExecutionResult>.from(
      latest.scriptResults,
    )..[blockId] = result;
    emit(latest.copyWith(scriptResults: nextResults, clearStatusMessage: true));
  }

  @override
  Future<void> close() async {
    _retryTimer?.cancel();
    // Before anything else, so that the store gets it before it is closed too.
    final last = finish();
    await super.close();
    await last;
  }

  String _resolveSelectedId(List<NoteDocument> notes, String? preferredId) {
    if (notes.isEmpty) {
      return '';
    }
    if (preferredId != null && notes.any((n) => n.id == preferredId)) {
      return preferredId;
    }
    return notes.first.id;
  }
}
