import 'dart:async';
import 'dart:convert';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_patch_notes/realm_patch_notes.dart';
import 'package:realm_ui/realm_ui.dart';

import 'app_version.dart';
import 'notice_plate.dart';
import 'updates/app_updates.dart';

/// The patch notes of this version, and which of them are new to the player of
/// this device.
class AppPatchNotes(final PatchNotes notes, final AppStorage _storage)
    extends ChangeNotifier {
  static const _seenKey = 'patch_notes.seen';

  /// Enough for the changes of some weeks. Older ones are never new.
  static const _kept = 200;

  /// Reads what the build put in [bundle]. Returns `null` if there is nothing,
  /// because the app works without it.
  static Future<AppPatchNotes?> load(
    AssetBundle bundle,
    AppStorage storage,
  ) async {
    try {
      final text = await bundle
          .loadString('assets/patch_notes.json', cache: false)
          .timeout(const Duration(seconds: 3));
      final notes = PatchNotes.fromJson(
        jsonDecode(text) as Map<String, Object?>,
      );
      if (notes.days.isEmpty) return null;
      // Everything is new to a new player, so nothing is.
      final isFirst = storage.read(_seenKey) == null;
      final loaded = AppPatchNotes(notes, storage);
      if (isFirst) loaded.markSeen();
      return loaded;
    } on Object {
      return null;
    }
  }

  /// What this version is called, such as `2027.1.31.2`.
  String get version => notes.version!;

  late Set<String> _seen = {...?_storage.read(_seenKey)?.split('\n')};

  Iterable<String> get _ids =>
      notes.days.expand((day) => day.changes).map((change) => change.id);

  /// Whether the app was updated and the player has not looked yet.
  bool get hasNew {
    final oldest = _seen.fold<String?>(
      null,
      (oldest, id) => oldest == null || id.compareTo(oldest) < 0 ? id : oldest,
    );
    return _ids.any(
      (id) => !_seen.contains(id) && id.compareTo(oldest ?? '') > 0,
    );
  }

  /// The player has looked, or does not want to.
  void markSeen() {
    // With those of a newer version, if this one is from before it.
    final all = {..._seen, ..._ids}.toList()..sort((a, b) => b.compareTo(a));
    _seen = all.take(_kept).toSet();
    _storage.write(_seenKey, _seen.join('\n'));
    notifyListeners();
  }
}

/// Gives the patch notes to the app in [child].
class AppPatchNotesScope extends InheritedNotifier<AppPatchNotes> {
  /// [patchNotes] are `null` if the build has none.
  const AppPatchNotesScope({
    required AppPatchNotes? patchNotes,
    required super.child,
    super.key,
  }) : super(notifier: patchNotes);

  /// The patch notes, or `null` if there are none.
  static AppPatchNotes? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppPatchNotesScope>()
      ?.notifier;
}

/// Opens everything that is new, by version. [words] are those of the cards.
Future<void> showPatchNotesPage(
  BuildContext context,
  AppPatchNotes patchNotes, {
  required GameWords words,
}) {
  patchNotes.markSeen();
  return showRealmPage(
    context: context,
    canDismiss: true,
    builder: (_) => _PatchNotesPage(notes: patchNotes.notes, words: words),
  );
}

/// Says after an update that there is something new. Takes no room otherwise,
/// nor while [UpdateNotice] offers the next version.
class const PatchNotesNotice({required final GameWords words, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final patchNotes = AppPatchNotesScope.maybeOf(context);
    if (patchNotes == null || !patchNotes.hasNew) {
      return const SizedBox.shrink();
    }
    final updates = AppUpdatesScope.maybeOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([updates]),
      builder: (context, _) => updates?.isReady ?? false
          ? const SizedBox.shrink()
          : _notice(context, patchNotes),
    );
  }

  Widget _notice(BuildContext context, AppPatchNotes patchNotes) => NoticePlate(
    key: const ValueKey('corsair_patch_notes_notice'),
    text: 'Updated to version ${patchNotes.version}.',
    actions: [
      NamedButton(
        name: 'corsair_patch_notes_open',
        label: "What's New",
        onPressed: () =>
            unawaited(showPatchNotesPage(context, patchNotes, words: words)),
      ),
      named(
        'corsair_patch_notes_dismiss',
        (key) => RealmIconButton(
          key: key,
          tooltip: 'Dismiss',
          onPressed: patchNotes.markSeen,
          icon: const Icon(RealmIcons.close),
        ),
      ),
    ],
  );
}

class const _PatchNotesPage({
  required final PatchNotes notes,
  required final GameWords words,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return RealmPage(
      key: const ValueKey('corsair_patch_notes_page'),
      topBar: RealmTopBar(
        leading: named(
          'corsair_patch_notes_back',
          (key) => RealmBackButton(key: key),
        ),
        title: const Text('Patch Notes'),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: notes.days.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (context, index) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: index > 0
                ? _Day(day: notes.days[index - 1], words: words)
                : Text(
                    'This is version ${notes.version}'
                    '${appVersion == null ? '' : ' (build $appVersion)'}.',
                    style: texts.small,
                  ),
          ),
        ),
      ),
    );
  }
}

/// What a [day] brought, with a heading for each kind.
class const _Day({required final PatchDay day, required final GameWords words})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final notes = day.notes;
    return RealmCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          Semantics(header: true, child: Text(day.name, style: texts.title)),
          for (final kind in PatchNoteKind.values)
            if (notes.any((note) => note.kind == kind)) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  header: true,
                  child: Text(kind.label, style: texts.label),
                ),
              ),
              for (final note in notes)
                if (note.kind == kind)
                  Row(
                    crossAxisAlignment: .start,
                    spacing: 8,
                    children: [
                      const ExcludeSemantics(child: Text('•')),
                      Expanded(
                        child: Text(
                          note.text.replaceAll('Energy', words.energy),
                        ),
                      ),
                    ],
                  ),
            ],
        ],
      ),
    );
  }
}
