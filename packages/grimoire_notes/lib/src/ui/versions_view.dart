import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';
import '../cubit/note_versions_cubit.dart';
import 'expandable_tile.dart';
import 'note_reader.dart';

/// The earlier versions of a note. The person can read them, and bring one back.
///
/// It is a part of the page and no dialog, so that locking the vault closes it.
class VersionsView extends StatefulWidget {
  /// Creates a view of the versions of [note].
  const VersionsView({required this.note, required this.onDone, super.key});

  /// The note as it is now.
  final NoteDocument note;

  /// Goes back to the note.
  final VoidCallback onDone;

  @override
  State<VersionsView> createState() => _VersionsViewState();
}

class _VersionsViewState extends State<VersionsView> {
  late final NoteVersionsCubit _versions = context
      .read<GrimoireWorkspaceCubit>()
      .versionsOf(widget.note.id);
  bool _isRestoring = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Saves what was just typed first, because that makes a version of what was
  /// there before.
  Future<void> _load() async {
    await context.read<GrimoireWorkspaceCubit>().flush();
    if (mounted) {
      await _versions.load();
    }
  }

  @override
  void dispose() {
    unawaited(_versions.close());
    super.dispose();
  }

  Future<void> _restore(NoteDocument version) async {
    final toasts = RealmToasts.of(context);
    setState(() => _isRestoring = true);
    final isDone = await context.read<GrimoireWorkspaceCubit>().restoreVersion(
      version,
    );
    if (!mounted) {
      return;
    }
    setState(() => _isRestoring = false);
    if (isDone) {
      toasts.show('This version is back. The text before it is kept too.');
      widget.onDone();
    }
  }

  static String _time(DateTime time) {
    final local = time.toLocal();
    String two(int number) => '$number'.padLeft(2, '0');
    return '${local.englishShort}, ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    mainAxisSize: .min,
    spacing: 12,
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          identifier: 'grimoire_back_to_note',
          child: RealmButton.quiet(
            key: const ValueKey('grimoire_back_to_note'),
            icon: const Icon(RealmIcons.arrowLeft),
            onPressed: widget.onDone,
            child: const Text('Back to the note'),
          ),
        ),
      ),
      Semantics(
        header: true,
        child: Text(
          'Earlier versions of "${widget.note.title}"',
          style: context.texts.heading,
        ),
      ),
      BlocBuilder<NoteVersionsCubit, NoteVersionsState>(
        bloc: _versions,
        builder: (context, state) => switch (state) {
          NoteVersionsLoading() => const Center(child: RealmSpinner()),
          NoteVersionsFailure(:final message) => Column(
            crossAxisAlignment: .start,
            spacing: 12,
            children: [
              Semantics(liveRegion: true, child: Text(message)),
              Semantics(
                identifier: 'grimoire_versions_retry',
                child: RealmButton.soft(
                  key: const ValueKey('grimoire_versions_retry'),
                  onPressed: () => unawaited(_load()),
                  child: const Text('Try again'),
                ),
              ),
            ],
          ),
          NoteVersionsReady(versions: []) => const Text(
            'There are none yet. While you write, one is kept every ten '
            'minutes, and one from before each longer break.',
          ),
          NoteVersionsReady(:final versions, :final open) => Column(
            crossAxisAlignment: .stretch,
            spacing: 12,
            children: [
              const Text(
                'Versions of the last day are about ten minutes apart. Before that, '
                'there is one for each day.',
              ),
              RealmCard(
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    for (final version in versions) _row(version, open),
                  ],
                ),
              ),
            ],
          ),
        },
      ),
    ],
  );

  Widget _row(NoteVersion version, OpenVersion? open) => ExpandableTile(
    key: ValueKey('grimoire_version_row_${version.revision}'),
    name: 'grimoire_version',
    id: '${version.revision}',
    icon: RealmIcons.clock,
    title: _time(version.savedAt),
    isOpen: open?.revision == version.revision,
    onToggle: () => unawaited(_versions.toggle(version.revision)),
    builder: (context) => switch (open!) {
      VersionOpening() => const Center(child: RealmSpinner()),
      VersionNotOpened(:final message) => Semantics(
        liveRegion: true,
        child: Text(message),
      ),
      VersionOpened(:final note) => Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          Text(note.title, style: context.texts.name),
          NoteReader(note: note),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              identifier: 'grimoire_restore_version',
              child: RealmButton(
                key: const ValueKey('grimoire_restore_version'),
                icon: const Icon(RealmIcons.arrowCounterClockwise),
                onPressed: _isRestoring
                    ? null
                    : () => unawaited(_restore(note)),
                child: const Text('Restore this version'),
              ),
            ),
          ),
        ],
      ),
    },
  );
}
