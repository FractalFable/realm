import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_a2ui/realm_a2ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';
import 'block_menu.dart';
import 'export_dialog.dart';
import 'import_dialog.dart';
import 'leave_notes.dart';
import 'note_links.dart';
import 'note_list.dart';
import 'note_tags.dart';
import 'note_text_fields.dart';
import 'saving_status.dart';
import 'trash_view.dart';
import 'versions_view.dart';

/// Responsive, white-label workspace screen for Grimoire E2EE interactive
/// notes.
class GrimoireWorkspaceScreen extends StatefulWidget {
  /// Creates a [GrimoireWorkspaceScreen] using [bootstrap] branding and
  /// capabilities.
  const GrimoireWorkspaceScreen({
    required this.bootstrap,
    super.key,
    this.onLock,
    this.onAsk,
    this.actions = const [],
    this.banner,
    this.saveFile,
    this.pickImport,
    this.canPickFolder = false,
  });

  /// Runtime instance branding and capability flags.
  final AppBootstrap bootstrap;

  /// Closes the vault. Without it, there is no such button.
  final VoidCallback? onLock;

  /// Lets the person ask something about their notes. It gets what shows one of
  /// them. Without it, there is no such button.
  final void Function(ValueChanged<String> showNote)? onAsk;

  /// More buttons for the top bar.
  final List<Widget> actions;

  /// Above everything else, such as a warning that this is only a demo.
  final Widget? banner;

  /// Saves an export on the device. Without it, there is no such button.
  final SaveExport? saveFile;

  /// Asks for the files of an import. Without it, there is no such button.
  final PickImport? pickImport;

  /// Whether [pickImport] can ask for a whole folder.
  final bool canPickFolder;

  @override
  State<GrimoireWorkspaceScreen> createState() =>
      _GrimoireWorkspaceScreenState();
}

class _GrimoireWorkspaceScreenState extends State<GrimoireWorkspaceScreen> {
  final TextEditingController _searchController = TextEditingController();
  late final AppLifecycleListener _lifecycle;

  /// Whether a small screen shows the note, and not the list.
  bool _isReading = false;

  /// What is in the place of the note.
  _Pane _pane = .note;

  /// Without an assistant, nobody needs to know what it may read.
  bool get _hasAi => widget.bootstrap.capabilities.aiAssistantEnabled;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<GrimoireWorkspaceCubit>();
    _lifecycle = AppLifecycleListener(
      // The page may be closed next, or never come back.
      onInactive: () => unawaited(cubit.flush()),
      onHide: () => unawaited(cubit.flush()),
      onShow: () => unawaited(cubit.refresh()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    return BlocBuilder<GrimoireWorkspaceCubit, GrimoireWorkspaceState>(
      builder: (context, state) {
        return RealmPage(
          key: const ValueKey('grimoire_scaffold'),
          topBar: RealmTopBar(
            title: Text(
              widget.bootstrap.branding.name,
              key: const ValueKey('grimoire_title'),
            ),
            actions: [
              if (widget.onAsk case final onAsk?
                  when state is GrimoireWorkspaceReady && _hasAi)
                Semantics(
                  identifier: 'grimoire_ask_button',
                  child: RealmIconButton(
                    key: const ValueKey('grimoire_ask_button'),
                    tooltip: 'Ask your notes',
                    icon: const Icon(RealmIcons.sparkle),
                    onPressed: () => onAsk(_showNote),
                  ),
                ),
              ...widget.actions,
              if (widget.onLock case final onLock?)
                Semantics(
                  identifier: 'grimoire_lock_button',
                  child: RealmIconButton(
                    key: const ValueKey('grimoire_lock_button'),
                    tooltip: 'Lock vault',
                    icon: const Icon(RealmIcons.lock),
                    onPressed: () async {
                      if (await mayLeaveNotes(context)) {
                        onLock();
                      }
                    },
                  ),
                ),
            ],
          ),
          child: switch (state) {
            GrimoireWorkspaceLoading() => const Center(child: RealmSpinner()),
            GrimoireWorkspaceFailure(:final message) => Center(
              child: RealmCard(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      Text(message),
                      const SizedBox(height: 12),
                      RealmButton(
                        onPressed: () => unawaited(cubit.load()),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GrimoireWorkspaceReady() => _ReadyWorkspaceView(
              state: state,
              aiEnabled: _hasAi,
              isReading: _isReading,
              pane: _pane,
              onShowList: () => setState(() {
                _isReading = false;
                _pane = .note;
              }),
              onShowTrash: () => setState(() => _pane = .trash),
              onExport: switch (widget.saveFile) {
                null => null,
                final save => () => unawaited(askToExport(context, save)),
              },
              onImport: switch (widget.pickImport) {
                null => null,
                final pick => () => unawaited(
                  askToImport(
                    context,
                    pick,
                    canPickFolder: widget.canPickFolder,
                    asksAboutAi: _hasAi,
                  ),
                ),
              },
              onShowVersions: () => setState(() => _pane = .versions),
              onShowNote: () => setState(() => _pane = .note),
              banner: widget.banner,
              searchController: _searchController,
              onSearchChanged: cubit.updateSearchQuery,
              onSelectNote: _showNote,
              onFilterByTag: cubit.filterByTag,
              onShowTag: (tag) {
                cubit
                  ..updateSearchQuery('')
                  ..filterByTag(tag);
                _searchController.clear();
                setState(() {
                  _isReading = false;
                  _pane = .note;
                });
              },
              onCreateNote: () => unawaited(_showCreateNoteDialog(context)),
              onDeleteNote: (note) => _moveToTrash(context, note),
              onRunScript: (blockId, permissions) => unawaited(
                cubit.runScriptBlock(blockId, approvedPermissions: permissions),
              ),
            ),
          },
        );
      },
    );
  }

  void _showNote(String id) {
    context.read<GrimoireWorkspaceCubit>().selectNote(id);
    setState(() {
      _isReading = true;
      _pane = .note;
    });
  }

  /// Asks nothing, because the note can come back.
  void _moveToTrash(BuildContext context, NoteDocument note) {
    unawaited(context.read<GrimoireWorkspaceCubit>().moveToTrash(note.id));
    RealmToasts.of(context).show('Moved to the trash.');
    setState(() => _isReading = false);
  }

  Future<void> _showCreateNoteDialog(BuildContext context) async {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    final result =
        await showRealmDialog<({String title, bool excludeFromCloudAi})>(
          context: context,
          builder: (_) => _CreateNoteDialog(asksAboutAi: _hasAi),
        );
    if (result != null && mounted) {
      setState(() {
        _isReading = true;
        _pane = .note;
      });
      await cubit.createNote(
        title: result.title,
        excludeFromCloudAi: result.excludeFromCloudAi,
      );
    }
  }
}

/// What a part of the screen shows.
enum _Pane { note, versions, trash }

class _CreateNoteDialog extends StatefulWidget {
  const _CreateNoteDialog({required this.asksAboutAi});

  final bool asksAboutAi;

  @override
  State<_CreateNoteDialog> createState() => _CreateNoteDialogState();
}

class _CreateNoteDialogState extends State<_CreateNoteDialog> {
  final TextEditingController _titleController = TextEditingController();
  bool _excludeFromCloudAi = true;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _create() {
    final title = _titleController.text.trim();
    if (title.isNotEmpty) {
      Navigator.of(context)
          .pop((title: title, excludeFromCloudAi: _excludeFromCloudAi));
    }
  }

  @override
  Widget build(BuildContext context) => RealmDialog(
    title: const Text('New note'),
    content: Column(
      mainAxisSize: .min,
      children: [
        Semantics(
          identifier: 'grimoire_new_note_title',
          child: RealmTextField(
            key: const ValueKey('grimoire_new_note_title'),
            controller: _titleController,
            autofocus: true,
            textCapitalization: .sentences,
            label: 'Note title',
            onSubmitted: (_) => _create(),
          ),
        ),
        if (widget.asksAboutAi) ...[
          const SizedBox(height: 12),
          Semantics(
            identifier: 'grimoire_new_note_cloud_ai',
            child: RealmSwitchTile(
              key: const ValueKey('grimoire_new_note_cloud_ai'),
              title: const Text('Cloud AI may read this'),
              subtitle: const Text(
                'Parts of it are sent when you ask something that it fits.',
              ),
              value: !_excludeFromCloudAi,
              onChanged: (isAllowed) =>
                  setState(() => _excludeFromCloudAi = !isAllowed),
            ),
          ),
        ],
      ],
    ),
    actions: [
      RealmButton.quiet(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      Semantics(
        identifier: 'grimoire_new_note_submit',
        child: RealmButton(
          key: const ValueKey('grimoire_new_note_submit'),
          onPressed: _create,
          child: const Text('Create'),
        ),
      ),
    ],
  );
}

class _ReadyWorkspaceView extends StatelessWidget {
  const _ReadyWorkspaceView({
    required this.state,
    required this.aiEnabled,
    required this.isReading,
    required this.pane,
    required this.onShowList,
    required this.onShowTrash,
    required this.onExport,
    required this.onImport,
    required this.onShowVersions,
    required this.onShowNote,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSelectNote,
    required this.onFilterByTag,
    required this.onShowTag,
    required this.onCreateNote,
    required this.onDeleteNote,
    required this.onRunScript,
    this.banner,
  });

  final GrimoireWorkspaceReady state;
  final bool aiEnabled;
  final bool isReading;
  final _Pane pane;
  final VoidCallback onShowList;
  final VoidCallback onShowTrash;
  final VoidCallback? onExport;
  final VoidCallback? onImport;
  final VoidCallback onShowVersions;
  final VoidCallback onShowNote;
  final Widget? banner;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSelectNote;
  final ValueChanged<String> onFilterByTag;
  final ValueChanged<String> onShowTag;
  final VoidCallback onCreateNote;
  final ValueChanged<NoteDocument> onDeleteNote;
  final void Function(String blockId, Set<ScriptPermission> permissions)
  onRunScript;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isWide = constraints.maxWidth >= 900;
      final sidebar = NoteList(
        aiEnabled: aiEnabled,
        state: state,
        searchController: searchController,
        onSearchChanged: onSearchChanged,
        onSelectNote: onSelectNote,
        onFilterByTag: onFilterByTag,
        onCreateNote: onCreateNote,
        showsTrash: pane == .trash,
        onShowTrash: onShowTrash,
        onExport: onExport,
        onImport: onImport,
      );
      final workspace = switch ((pane, state.activeNote)) {
        (.trash, _) => TrashView(state: state),
        (.versions, final note?) => VersionsView(
          key: ValueKey(note.id),
          note: note,
          onDone: onShowNote,
        ),
        _ => _NoteWorkspacePane(
          state: state,
          aiEnabled: aiEnabled,
          onSelectNote: onSelectNote,
          onShowTag: onShowTag,
          onDeleteNote: onDeleteNote,
          onShowVersions: onShowVersions,
          onRunScript: onRunScript,
        ),
      };

      final notices = [?banner, ..._notices(state)];

      return Padding(
        padding: const EdgeInsets.all(16),
        child: isWide
            ? Row(
                crossAxisAlignment: .start,
                children: [
                  SizedBox(
                    width: 280,
                    child: SingleChildScrollView(child: sidebar),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: 12,
                        children: [...notices, workspace],
                      ),
                    ),
                  ),
                ],
              )
            : SingleChildScrollView(
                // Not a list that forgets what is out of sight: a field in there
                // has the focus and the selection.
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: [
                    ...notices,
                    if (pane != .trash &&
                        (!isReading || state.activeNote == null)) ...[
                      sidebar,
                      if (state.notes.isEmpty) workspace,
                    ] else ...[
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Semantics(
                          identifier: 'grimoire_all_notes_button',
                          child: RealmButton.quiet(
                            key: const ValueKey('grimoire_all_notes_button'),
                            icon: const Icon(RealmIcons.arrowLeft),
                            onPressed: onShowList,
                            child: const Text('All notes'),
                          ),
                        ),
                      ),
                      workspace,
                    ],
                  ],
                ),
              ),
      );
    },
  );

  static List<Widget> _notices(GrimoireWorkspaceReady state) => [
    if (state.isOffline)
      const _Notice(
        key: ValueKey('grimoire_offline_notice'),
        'No connection. You see the notes that this device has kept. What you '
        'write is sent later.',
      ),
    if (state.statusMessage case final message?)
      _Notice(key: const ValueKey('grimoire_status_message'), message),
    if (state.unreadableCount case final count when count > 0)
      _Notice(
        key: const ValueKey('grimoire_unreadable_notes'),
        '${count == 1 ? 'One note' : '$count notes'} cannot be read here. '
        'Another device may have a newer version of this app: load this page '
        'again. Nothing was deleted.',
      ),
  ];
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: RealmCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 12,
          children: [
            const Icon(RealmIcons.info),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    ),
  );
}

class _NoteWorkspacePane extends StatefulWidget {
  const _NoteWorkspacePane({
    required this.state,
    required this.aiEnabled,
    required this.onSelectNote,
    required this.onShowTag,
    required this.onDeleteNote,
    required this.onShowVersions,
    required this.onRunScript,
  });

  final GrimoireWorkspaceReady state;
  final bool aiEnabled;
  final ValueChanged<String> onSelectNote;
  final ValueChanged<String> onShowTag;
  final VoidCallback onShowVersions;
  final ValueChanged<NoteDocument> onDeleteNote;
  final void Function(String blockId, Set<ScriptPermission> permissions)
  onRunScript;

  @override
  State<_NoteWorkspacePane> createState() => _NoteWorkspacePaneState();
}

class _NoteWorkspacePaneState extends State<_NoteWorkspacePane> {
  /// The part that the person has just added, and wants to type in.
  String? _newBlockId;

  void _add(NoteDocument note, RichTextStyle style) {
    final id = GrimoireWorkspaceCubit.nextBlockId(
      note,
      style == .checklist ? 'todo' : 'note',
    );
    setState(() => _newBlockId = id);
    context.read<GrimoireWorkspaceCubit>().addBlock(
      RichTextBlock(
        id: id,
        text: '',
        style: style,
        checked: style == .checklist ? false : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    final state = widget.state;
    final note = state.activeNote;
    if (note == null) {
      return const RealmCard(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            spacing: 12,
            children: [
              SleepingDragon(),
              Text(
                'There are no notes yet. Create the first one.',
                textAlign: .center,
              ),
            ],
          ),
        ),
      );
    }

    final backlinks = state.activeBacklinks;
    final titlesById = {
      for (final n in state.trash.followedBy(state.notes)) n.id: n.title,
    };

    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Row(
          children: [
            Expanded(
              child: NoteTitleField(note: note, onChanged: cubit.setTitle),
            ),
            Semantics(
              identifier: 'grimoire_versions_button',
              child: RealmIconButton(
                key: const ValueKey('grimoire_versions_button'),
                tooltip: 'Earlier versions',
                icon: const Icon(RealmIcons.clock),
                onPressed: widget.onShowVersions,
              ),
            ),
            Semantics(
              identifier: 'grimoire_delete_note_button',
              child: RealmIconButton(
                key: const ValueKey('grimoire_delete_note_button'),
                tooltip: 'Move to the trash',
                icon: const Icon(RealmIcons.delete),
                onPressed: () => widget.onDeleteNote(note),
              ),
            ),
          ],
        ),
        Wrap(
          crossAxisAlignment: .center,
          spacing: 8,
          runSpacing: 8,
          children: [
            SavingStatus(state.saving),
            if (widget.aiEnabled)
              Semantics(
                identifier: 'grimoire_cloud_ai_chip',
                child: RealmChip(
                  key: const ValueKey('grimoire_cloud_ai_chip'),
                  selected: !note.excludeFromCloudAi,
                  child: const Text('Cloud AI may read this'),
                  onSelected: (isAllowed) =>
                      cubit.setCloudAi({note.id}, isAllowed: isAllowed),
                ),
              ),
            if (backlinks.isNotEmpty)
              RealmTag(
                key: const ValueKey('grimoire_backlinks_chip'),
                child: Text('Backlinks: ${backlinks.length}'),
              ),
            NoteTags(
              note: note,
              allTags: state.allTags,
              onShowTag: widget.onShowTag,
            ),
          ],
        ),
        if (backlinks.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final backlinkId in backlinks)
                RealmChip.action(
                  key: ValueKey('grimoire_backlink_$backlinkId'),
                  icon: const Icon(RealmIcons.link, size: 18),
                  child: Text('From: ${titlesById[backlinkId] ?? backlinkId}'),
                  onPressed: () => widget.onSelectNote(backlinkId),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        for (final (index, block) in note.blocks.indexed)
          Padding(
            // It keeps its state, such as the focus, when it moves.
            key: ValueKey((note.id, block.id)),
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildBlockWidget(
              context,
              block,
              titlesById,
              moves: (
                up: index == 0
                    ? null
                    : () => cubit.moveBlock(block.id, isUp: true),
                down: index == note.blocks.length - 1
                    ? null
                    : () => cubit.moveBlock(block.id, isUp: false),
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (style, name, icon, label) in const [
              (
                RichTextStyle.paragraph,
                'grimoire_add_text_block',
                RealmIcons.textAlignLeft,
                'Add text',
              ),
              (
                RichTextStyle.checklist,
                'grimoire_add_checklist_block',
                RealmIcons.checkSquare,
                'Add task',
              ),
            ])
              Semantics(
                identifier: name,
                child: RealmButton.soft(
                  key: ValueKey(name),
                  icon: Icon(icon),
                  onPressed: () => _add(note, style),
                  child: Text(label),
                ),
              ),
            Semantics(
              identifier: 'grimoire_add_link_block',
              child: RealmButton.soft(
                key: const ValueKey('grimoire_add_link_block'),
                icon: const Icon(RealmIcons.link),
                onPressed: () => unawaited(addNoteLink(context, note.id)),
                child: const Text('Add link'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBlockWidget(
    BuildContext context,
    NoteBlock block,
    Map<String, String> titlesById, {
    required BlockMoves moves,
  }) => switch (block) {
    RichTextBlock() => TextBlockEditor(
      block: block,
      takesFocus: block.id == _newBlockId,
      onChanged: context.read<GrimoireWorkspaceCubit>().updateBlock,
      moves: moves,
      onDelete: () =>
          context.read<GrimoireWorkspaceCubit>().deleteBlock(block.id),
    ),
    _ => Row(
      crossAxisAlignment: .start,
      children: [
        Expanded(child: _buildCard(context, block, titlesById)),
        BlockMenu(
          name: 'grimoire_block_menu_${block.id}',
          moves: moves,
          onDelete: () =>
              context.read<GrimoireWorkspaceCubit>().deleteBlock(block.id),
        ),
      ],
    ),
  };

  Widget _buildCard(
    BuildContext context,
    NoteBlock block,
    Map<String, String> titlesById,
  ) => switch (block) {
    RichTextBlock() => const SizedBox.shrink(), // Has no card.
    NoteLinkBlock() => NoteLinkCard(
      block: block,
      title: titlesById[block.targetNoteId],
      isInTrash: widget.state.trash.any(
        (note) => note.id == block.targetNoteId,
      ),
      onOpen: () => widget.onSelectNote(block.targetNoteId),
    ),
    WebEmbedBlock() => RealmCard(
      key: ValueKey('grimoire_embed_${block.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              children: [
                const Icon(RealmIcons.globe, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    block.title ?? block.url.host,
                    style: context.texts.name,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Sandboxed HTTPS embed (${block.url.host}) — zero vault key access.',
              style: context.texts.small,
            ),
            RealmSwitchTile(
              key: ValueKey('grimoire_embed_toggle_${block.id}'),
              padding: EdgeInsets.zero,
              title: const Text('Allow interactive embed'),
              value: block.allowInteractive,
              onChanged: (allow) =>
                  context.read<GrimoireWorkspaceCubit>().updateBlock(
                    WebEmbedBlock(
                      id: block.id,
                      url: block.url,
                      title: block.title,
                      allowInteractive: allow,
                    ),
                  ),
            ),
          ],
        ),
      ),
    ),
    ScriptBlock() => _ScriptBlockCard(
      block: block,
      aiEnabled: widget.aiEnabled,
      result: widget.state.scriptResults[block.id],
      onRun: (approved) => widget.onRunScript(block.id, approved),
    ),
    A2uiBlock() => RealmA2uiHost(
      aiEnabled: widget.aiEnabled,
      surfaceId: block.surfaceId,
      initialMessages: [
        block.cachedSurfaceJson ??
            {
              'version': '1.0',
              'createSurface': {
                'surfaceId': block.surfaceId,
                'catalogId': RealmA2uiHost.basicCatalogId,
                'components': [
                  {'id': 'root', 'component': 'Card', 'child': 'summary'},
                  {
                    'id': 'summary',
                    'component': 'Text',
                    'text': block.prompt ?? 'Local RAG A2UI Surface Ready',
                  },
                ],
              },
            },
      ],
    ),
  };
}

class _ScriptBlockCard extends StatefulWidget {
  const _ScriptBlockCard({
    required this.block,
    required this.aiEnabled,
    required this.result,
    required this.onRun,
  });

  final ScriptBlock block;
  final bool aiEnabled;
  final ScriptExecutionResult? result;
  final ValueChanged<Set<ScriptPermission>> onRun;

  @override
  State<_ScriptBlockCard> createState() => _ScriptBlockCardState();
}

class _ScriptBlockCardState extends State<_ScriptBlockCard> {
  late Set<ScriptPermission> _approved = Set.of(
    widget.block.grantedPermissions,
  );

  @override
  void didUpdateWidget(_ScriptBlockCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.id != widget.block.id ||
        oldWidget.block.grantedPermissions != widget.block.grantedPermissions) {
      _approved = Set.of(widget.block.grantedPermissions);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;

    return RealmCard(
      key: ValueKey('grimoire_script_${widget.block.id}'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              children: [
                const Icon(RealmIcons.terminal, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${widget.block.title ?? 'Sandboxed Script'} '
                    '(${widget.block.language.name})',
                    style: context.texts.name,
                  ),
                ),
                RealmButton.soft(
                  key: ValueKey('grimoire_script_run_${widget.block.id}'),
                  icon: const Icon(RealmIcons.play),
                  child: const Text('Run'),
                  onPressed: () => widget.onRun(Set.unmodifiable(_approved)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              widget.block.source,
              style: context.texts.body.copyWith(fontFamily: 'monospace'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final permission in ScriptPermission.values)
                  RealmChip(
                    key: ValueKey(
                      'grimoire_script_perm_${widget.block.id}_${permission.name}',
                    ),
                    selected: _approved.contains(permission),
                    child: Text(permission.name),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _approved.add(permission);
                        } else {
                          _approved.remove(permission);
                        }
                      });
                    },
                  ),
              ],
            ),
            if (result != null) ...[
              const SizedBox(height: 12),
              switch (result) {
                ScriptValueResult(:final summary, :final data) => Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(summary, style: context.texts.body),
                    const SizedBox(height: 4),
                    Text(
                      data.toString(),
                      style: context.texts.small.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
                ScriptA2uiResult(:final surfaceId, :final messages) =>
                  RealmA2uiHost(
                    aiEnabled: widget.aiEnabled,
                    surfaceId: surfaceId,
                    initialMessages: messages,
                  ),
                ScriptErrorResult(:final message) => Text(
                  message,
                  style: context.texts.body.copyWith(
                    color: context.colors.danger,
                  ),
                ),
              },
            ],
          ],
        ),
      ),
    );
  }
}
