import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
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
    super.key,
    this.onLock,
    this.actions = const [],
    this.banner,
  });

  /// Where the notes are.
  final LocalVaultStore store;

  /// The name of the app and what the server offers.
  final AppBootstrap bootstrap;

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

  @override
  void initState() {
    super.initState();
    unawaited(_cubit.load());
    _active = this;
    _registerDebugExtension();
  }

  @override
  void dispose() {
    if (identical(_active, this)) {
      _active = null;
    }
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

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _cubit,
    child: GrimoireWorkspaceScreen(
      bootstrap: widget.bootstrap,
      onLock: widget.onLock,
      actions: widget.actions,
      banner: widget.banner,
      saveFile: device.saveFile,
    ),
  );
}
