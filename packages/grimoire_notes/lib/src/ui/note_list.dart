import 'package:flutter/widgets.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// All notes, or those that the search finds, with the words marked.
class NoteList extends StatelessWidget {
  /// Creates the list with its search field.
  const NoteList({
    required this.aiEnabled,
    required this.state,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSelectNote,
    required this.onFilterByTag,
    required this.onCreateNote,
    required this.showsTrash,
    required this.onShowTrash,
    required this.onExport,
    required this.onImport,
    super.key,
  });

  /// Whether to show which notes the assistant may not read.
  final bool aiEnabled;

  /// The notes, and what the search found.
  final GrimoireWorkspaceReady state;

  /// Holds the words, also while a small screen shows a note instead.
  final TextEditingController searchController;

  /// Gets the words after every change.
  final ValueChanged<String> onSearchChanged;

  /// Gets the tag that notes need, or an empty text for all notes.
  final ValueChanged<String> onFilterByTag;

  /// Opens a note.
  final ValueChanged<String> onSelectNote;

  /// Starts a new note.
  final VoidCallback onCreateNote;

  /// Whether the trash is open, and no note.
  final bool showsTrash;

  /// Opens the trash.
  final VoidCallback onShowTrash;

  /// Saves all notes as a file, if that is possible here.
  final VoidCallback? onExport;

  /// Makes notes of files, if that is possible here.
  final VoidCallback? onImport;

  static String _firstLine(NoteDocument note) => note.blocks
      .whereType<RichTextBlock>()
      .map((block) => block.text.trim())
      .firstWhere((text) => text.isNotEmpty, orElse: () => '')
      .split('\n')
      .first;

  @override
  Widget build(BuildContext context) {
    final activeId = state.activeNote?.id ?? '';
    // A title changes while the person types, and the hits only once it is saved.
    final titles = {for (final note in state.notes) note.id: note.title};
    final isSearching = state.searchQuery.trim().isNotEmpty;
    final hits = state.searchHits;
    final filter = state.tagFilter;
    // The chosen one stays until the note that lost it is saved.
    final tags = {...state.allTags, if (filter.isNotEmpty) filter};
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          identifier: 'grimoire_search_field',
          child: RealmTextField(
            key: const ValueKey('grimoire_search_field'),
            controller: searchController,
            label: 'Search notes',
            prefix: const Icon(RealmIcons.search),
            suffix: state.searchQuery.isEmpty
                ? null
                : Semantics(
                    identifier: 'grimoire_search_clear',
                    child: RealmIconButton(
                      key: const ValueKey('grimoire_search_clear'),
                      tooltip: 'Clear search',
                      icon: const Icon(RealmIcons.close),
                      onPressed: () {
                        searchController.clear();
                        onSearchChanged('');
                      },
                    ),
                  ),
            // It would change names and words of other languages.
            autocorrect: false,
            textInputAction: .search,
            onChanged: onSearchChanged,
          ),
        ),
        const SizedBox(height: 10),
        Semantics(
          identifier: 'grimoire_new_note_button',
          child: RealmButton.soft(
            key: const ValueKey('grimoire_new_note_button'),
            icon: const Icon(RealmIcons.filePlus),
            onPressed: onCreateNote,
            child: const Text('New note'),
          ),
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            identifier: 'grimoire_tag_filter',
            child: RealmSelect<String>(
              key: const ValueKey('grimoire_tag_filter'),
              label: 'Tag',
              value: filter,
              options: [
                const RealmOption(
                  value: '',
                  identifier: 'grimoire_tag_filter_all',
                  key: ValueKey('grimoire_tag_filter_all'),
                  child: Text('All notes'),
                ),
                for (final tag in tags)
                  RealmOption(
                    value: tag,
                    identifier: 'grimoire_tag_filter_$tag',
                    key: ValueKey('grimoire_tag_filter_$tag'),
                    child: Text('#$tag'),
                  ),
              ],
              onChanged: onFilterByTag,
            ),
          ),
        ],
        const SizedBox(height: 10),
        if ((isSearching || filter.isNotEmpty) && hits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                hits.length == 1
                    ? '1 note found'
                    : '${hits.length} notes found',
                key: const ValueKey('grimoire_search_count'),
                style: context.texts.small,
              ),
            ),
          ),
        RealmCard(
          child: hits.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(
                    liveRegion: isSearching,
                    child: Text(
                      state.notes.isEmpty ? 'No notes yet.' : 'No notes match.',
                    ),
                  ),
                )
              : Column(
                  mainAxisSize: .min,
                  children: [
                    for (final hit in hits)
                      RealmTile(
                        key: ValueKey('grimoire_note_${hit.note.id}'),
                        selected: !showsTrash && hit.note.id == activeId,
                        leading: Icon(
                          aiEnabled && hit.note.excludeFromCloudAi
                              ? RealmIcons.shield
                              : RealmIcons.notePencil,
                        ),
                        title: titleOf(
                          titles[hit.note.id] ?? hit.note.title,
                          hit,
                        ),
                        subtitle: subtitleOf(hit),
                        onPressed: () => onSelectNote(hit.note.id),
                      ),
                  ],
                ),
        ),
        if (showsTrash || state.trash.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            identifier: 'grimoire_trash_button',
            child: RealmButton.quiet(
              key: const ValueKey('grimoire_trash_button'),
              icon: const Icon(RealmIcons.delete),
              onPressed: onShowTrash,
              child: Text('Trash (${state.trash.length})'),
            ),
          ),
        ],
        if (onImport != null) ...[
          const SizedBox(height: 10),
          Semantics(
            identifier: 'grimoire_import_button',
            child: RealmButton.quiet(
              key: const ValueKey('grimoire_import_button'),
              icon: const Icon(RealmIcons.fileArrowUp),
              onPressed: onImport,
              child: const Text('Import notes'),
            ),
          ),
        ],
        if (onExport != null && state.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            identifier: 'grimoire_export_button',
            child: RealmButton.quiet(
              key: const ValueKey('grimoire_export_button'),
              icon: const Icon(RealmIcons.download),
              onPressed: onExport,
              child: const Text('Export all notes'),
            ),
          ),
        ],
      ],
    );
  }

  /// The [title] of a note, with the words of the search marked.
  static Widget titleOf(String title, NoteSearchHit hit) =>
      _MarkedText(title, findSearchTerms(title, hit.matchedTerms));

  /// Where the words are, or how the note begins.
  static Widget? subtitleOf(NoteSearchHit hit) {
    if (hit.excerpt case NoteExcerpt(:final text, :final matches)) {
      return _MarkedText(text, matches, maxLines: 2);
    }
    final line = _firstLine(hit.note);
    return line.isEmpty ? null : Text(line, maxLines: 1, overflow: .ellipsis);
  }
}

/// A text with some of its parts marked.
class _MarkedText extends StatelessWidget {
  const _MarkedText(this.text, this.matches, {this.maxLines});

  final String text;
  final List<TextMatch> matches;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final mark = TextStyle(
      color: colors.onEmberSoft,
      backgroundColor: colors.emberSoft,
    );
    var end = 0;
    return Text.rich(
      TextSpan(
        children: [
          for (final match in matches) ...[
            TextSpan(text: text.substring(end, match.start)),
            TextSpan(
              text: text.substring(match.start, end = match.end),
              style: mark,
            ),
          ],
          TextSpan(text: text.substring(end)),
        ],
      ),
      maxLines: maxLines,
      overflow: maxLines == null ? null : .ellipsis,
    );
  }
}
