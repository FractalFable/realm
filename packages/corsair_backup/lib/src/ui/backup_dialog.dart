import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/backup_cubit.dart';
import '../cubit/backup_state.dart';
import '../repositories/backup_files.dart';
import '../repositories/backup_part.dart';

/// Lets the player save [parts] to a file, and restore them from one. Calls
/// [onRestored] after that.
Future<void> showBackupDialog(
  BuildContext context, {
  required List<BackupPart> parts,
  required VoidCallback onRestored,
  BackupFiles files = const DeviceBackupFiles(),
}) => showRealmDialog(
  context: context,
  builder: (_) => BlocProvider(
    create: (_) {
      final cubit = BackupCubit(
        parts: parts,
        files: files,
        onRestored: onRestored,
      );
      unawaited(cubit.load());
      return cubit;
    },
    child: const _BackupDialog(),
  ),
);

class const _BackupDialog() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BackupCubit>();
    void close() => Navigator.of(context).pop();
    return BlocBuilder<BackupCubit, BackupState>(
      builder: (context, state) => RealmDialog(
        key: const ValueKey('corsair_backup_dialog'),
        maxWidth: 520,
        fillsWidth: true,
        title: Text(switch (state) {
          BackupChosen() => 'Restore This Backup?',
          BackupBusy(isRestoring: true) || BackupRestored() => 'Restore',
          BackupBusy() || BackupReady() => 'Back Up and Restore',
        }),
        content: switch (state) {
          BackupBusy(:final isRestoring) => Center(
            child: Padding(
              padding: const .all(24),
              child: RealmSpinner(
                semanticsLabel: isRestoring
                    ? 'Restoring your backup'
                    : 'Looking at this device',
              ),
            ),
          ),
          final BackupReady ready => _Ready(ready),
          final BackupChosen chosen => _Chosen(chosen),
          BackupRestored(:final news) => _Restored(news),
        },
        actions: switch (state) {
          BackupBusy() ||
          BackupReady() => [_Button('close', 'Close', close, isMain: false)],
          BackupChosen() => [
            _Button(
              'back',
              'Back',
              () => unawaited(cubit.back()),
              isMain: false,
            ),
            _Button('restore', 'Restore', () => unawaited(cubit.restore())),
          ],
          BackupRestored() => [_Button('done', 'Done', close)],
        },
      ),
    );
  }
}

class const _Button(
  final String name,
  final String label,
  final VoidCallback onPressed, {
  final bool isMain = true,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_backup_$name',
    child: (isMain ? RealmButton.new : RealmButton.quiet)(
      key: ValueKey('corsair_backup_$name'),
      onPressed: onPressed,
      child: Text(label),
    ),
  );
}

class const _Ready(final BackupReady state) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<BackupCubit>();
    final texts = context.texts;
    final BackupReady(:contents, :found, :savedAs, :saveProblem, :openProblem) =
        state;
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        if (contents.isEmpty)
          const Text(
            'There is nothing to save on this device yet.',
            key: ValueKey('corsair_backup_empty'),
          )
        else ...[
          const Text(
            'This device keeps the following for you. Save it to a file, so '
            'that it cannot get lost, or to go on with it on another device.',
          ),
          _Lines(contents),
          Semantics(
            identifier: 'corsair_backup_save',
            child: RealmButton(
              key: const ValueKey('corsair_backup_save'),
              onPressed: () => unawaited(cubit.save()),
              icon: const Icon(RealmIcons.download),
              child: const Text('Save a Backup'),
            ),
          ),
        ],
        if (savedAs != null)
          _Notice('$savedAs is in your downloads.', isGood: true),
        if (saveProblem != null) _Notice(saveProblem, isGood: false),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text('Restore a Backup', style: texts.name),
        ),
        Text(
          'Adds what is missing here. All that you have now stays as it is.',
          style: texts.small,
        ),
        if (cubit.files.canPick)
          Semantics(
            identifier: 'corsair_backup_pick',
            child: RealmButton.outline(
              key: const ValueKey('corsair_backup_pick'),
              onPressed: () => unawaited(cubit.pick()),
              icon: const Icon(RealmIcons.folderOpen),
              child: const Text('Choose a File'),
            ),
          )
        else ...[
          Text(
            found.isEmpty
                ? 'There is no backup in your Downloads folder. Put one there, '
                      'and open this again.'
                : 'From your Downloads folder:',
          ),
          for (final file in found)
            Semantics(
              identifier: 'corsair_backup_file_${file.name}',
              child: RealmTile(
                key: ValueKey('corsair_backup_file_${file.name}'),
                title: Text(file.name),
                trailing: const Icon(RealmIcons.chevronRight),
                onPressed: () => unawaited(cubit.open(file)),
              ),
            ),
        ],
        if (openProblem != null) _Notice(openProblem, isGood: false),
      ],
    );
  }
}

class const _Chosen(final BackupChosen state) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final saved = state.file.savedAt.toLocal();
    String two(int number) => '$number'.padLeft(2, '0');
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Text(
          'Saved on ${saved.englishShort}, at '
          '${two(saved.hour)}:${two(saved.minute)}.',
        ),
        if (state.contents.isEmpty)
          const Text('There is nothing in it.')
        else
          _Lines(state.contents),
        const Text(
          'What is missing here gets added. All that you have now stays as it '
          'is.',
        ),
      ],
    );
  }
}

class const _Restored(final List<String> news) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      key: const ValueKey('corsair_backup_news'),
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        if (news.isEmpty) const Text('There was nothing to restore.'),
        for (final line in news) Text(line),
      ],
    ),
  );
}

class const _Lines(final List<String> lines) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      for (final line in lines)
        Row(
          crossAxisAlignment: .start,
          spacing: 8,
          children: [
            const ExcludeSemantics(child: Text('•')),
            Expanded(child: Text(line)),
          ],
        ),
    ],
  );
}

class const _Notice(final String text, {required final bool isGood})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isGood ? colors.leafSoft : colors.dangerSoft,
          borderRadius: .circular(12),
        ),
        child: Padding(
          padding: const .all(12),
          child: Text(
            text,
            key: ValueKey(
              isGood ? 'corsair_backup_saved' : 'corsair_backup_problem',
            ),
            style: context.texts.body.copyWith(
              color: isGood ? colors.onLeafSoft : colors.onDangerSoft,
            ),
          ),
        ),
      ),
    );
  }
}
