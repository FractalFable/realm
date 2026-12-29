import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:realm_a2ui/realm_a2ui.dart';
import 'package:realm_client/realm_client.dart' as device;
import 'package:realm_core/realm_core.dart';

/// The notes of one open [store].
class Workspace extends StatefulWidget {
  /// Creates a workspace that loads and saves its notes in [store].
  const Workspace({
    required this.store,
    required this.bootstrap,
    required this.openAi,
    super.key,
    this.onLock,
    this.actions = const [],
    this.banner,
  });

  /// Where the notes are.
  final LocalVaultStore store;

  /// The name of the app and what the server offers.
  final AppBootstrap bootstrap;

  /// Makes what answers questions about the notes. Called once.
  final AiRepository Function() openAi;

  /// Closes the vault, or `null` if there is none.
  final VoidCallback? onLock;

  /// More buttons for the top bar.
  final List<Widget> actions;

  /// Shown above the notes.
  final Widget? banner;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  static bool _hasDebugExtension = false;
  static _WorkspaceState? _active;

  late final _cubit = GrimoireWorkspaceCubit(
    vaultStore: widget.store,
    scriptRuntime: SandboxedScriptRuntime(
      a2uiCatalogId: RealmA2uiHost.basicCatalogId,
    ),
  );

  late final _notes = _WorkspaceNotes(_cubit);

  /// The conversation. It stays while the person looks at a note.
  late final _assistant = AssistantCubit(widget.openAi(), _notes);

  @override
  void initState() {
    super.initState();
    unawaited(_cubit.load());
    unawaited(_assistant.load());
    _active = this;
    _registerDebugExtension();
  }

  @override
  void dispose() {
    if (identical(_active, this)) {
      _active = null;
    }
    unawaited(_assistant.close());
    // Saves what was typed last. The vault waits for that before it closes.
    unawaited(_cubit.close());
    super.dispose();
  }

  /// Lets a developer's tools see how far the app is, without any note.
  static void _registerDebugExtension() {
    if (!kDebugMode || _hasDebugExtension) {
      return;
    }
    _hasDebugExtension = true;
    developer.registerExtension(
      'ext.realm.getState',
      (_, _) async => developer.ServiceExtensionResponse.result(
        jsonEncode({
          'app': 'grimoire',
          'mounted': _active != null,
          ...switch (_active?._cubit.state) {
            GrimoireWorkspaceReady(:final notes, :final saving) => {
              'status': 'ready',
              'noteCount': notes.length,
              'saving': saving.name,
            },
            GrimoireWorkspaceLoading() => {'status': 'loading'},
            GrimoireWorkspaceFailure() => {'status': 'failure'},
            null => const <String, Object?>{},
          },
        }),
      ),
    );
  }

  static Future<List<ImportFile>> _pickImport({required bool isFolder}) async =>
      [
        for (final file in await device.pickFiles(
          accept: '.md,.markdown,.txt,.zip,.json',
          isFolder: isFolder,
          reads: canImport,
          maxBytes: maxImportBytes,
        ))
          ImportFile(
            path: file.path,
            bytes: file.bytes,
            modified: file.modified,
            isTooLarge: file.isTooLarge,
          ),
      ];

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _cubit,
    child: GrimoireWorkspaceScreen(
      bootstrap: widget.bootstrap,
      onLock: widget.onLock,
      onAsk: (showNote) => unawaited(
        showAssistant(
          context,
          cubit: _assistant,
          notes: _notes,
          onOpenNote: showNote,
          pageOrigin: kIsWeb ? Uri.base.origin : null,
          isDemo: widget.onLock == null,
        ),
      ),
      actions: widget.actions,
      banner: widget.banner,
      saveFile: device.saveFile,
      pickImport: device.canPickFiles ? _pickImport : null,
      canPickFolder: device.canPickFolder,
    ),
  );
}

/// The notes on the screen, for the assistant. Those in the trash are not there.
class const _WorkspaceNotes(final GrimoireWorkspaceCubit _cubit)
    implements ReadableNotes {
  @override
  List<NoteDocument> get notes => switch (_cubit.state) {
    GrimoireWorkspaceReady(:final notes) => notes,
    _ => const [],
  };

  @override
  Stream<void> get changes => _cubit.stream;

  @override
  void setCloudAi(Set<String> ids, {required bool isAllowed}) =>
      _cubit.setCloudAi(ids, isAllowed: isAllowed);
}
