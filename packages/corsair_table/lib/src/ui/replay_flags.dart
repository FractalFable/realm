import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/replay_flags.dart';
import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import 'edge_shapes.dart';

final _wait = 'Wait ${TableCubit.replayFlagWait.inSeconds} seconds';

/// Sets a flag at the step that [cubit]'s replay shows. If there is one, the
/// player can change what happens there.
Future<void> flagReplayStep(BuildContext context, TableCubit cubit) async {
  final table = cubit.state;
  if (table is! TableActive || table.mode != .replay) return;
  final toasts = RealmToasts.of(context);
  final step = table.replayStep ?? 0;
  final flag = table.replayFlags.at(step);
  if (flag == null) {
    final isKept = cubit.setReplayFlag(ReplayFlag(step: step));
    toasts.show(
      isKept
          ? 'Flag set. The replay pauses at step $step. '
                'Press the flag again for other options.'
          : _noRoom,
    );
    return;
  }
  cubit.pauseReplay();
  final record = (cubit.state as TableActive).replayRecord;
  final change = await showRealmDialog<_Change>(
    context: context,
    // A tap beside it would lose the note.
    canDismiss: false,
    builder: (_) => _FlagDialog(flag: flag),
  );
  // Another replay can be open by now.
  if (change == null || cubit.isClosed) return;
  if (cubit.state case TableActive(mode: .replay, :final replayRecord)
      when identical(replayRecord, record)) {
    final isKept = switch (change.flag) {
      final changed? => cubit.setReplayFlag(changed),
      null => cubit.removeReplayFlags(step: step),
    };
    if (!isKept) toasts.show(_noRoom);
  }
}

const _noRoom =
    'This device has no room to keep your flags. They are here until you '
    'close the replay.';

/// Shows all flags of [cubit]'s replay, and goes to the one that is chosen.
Future<void> _showFlags(BuildContext context, TableCubit cubit) async {
  cubit.pauseReplay();
  final table = cubit.state;
  if (table is! TableActive) return;
  final record = table.replayRecord;
  final toasts = RealmToasts.of(context);
  final flags = table.replayFlags.all;
  final chosen = await showRealmDialog<_Chosen>(
    context: context,
    builder: (_) => _FlagsDialog(
      flags: [for (final flag in flags) (flag, cubit.replayTurnAt(flag.step))],
    ),
  );
  if (chosen == null || cubit.isClosed) return;
  if (cubit.state case TableActive(mode: .replay, :final replayRecord)
      when identical(replayRecord, record)) {
    if (chosen.step case final step?) {
      cubit.seekReplay(step);
    } else if (!cubit.removeReplayFlags()) {
      toasts.show(_noRoom);
    }
  }
}

/// The flag as it is now, or `null` to remove it.
typedef _Change = ({ReplayFlag? flag});

/// The step to go to, or `null` to remove all flags.
typedef _Chosen = ({int? step});

/// Sets or changes the flag at the step that is shown, and lists all of them.
class const ReplayFlagButtons({required final TableActive active, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final flags = active.replayFlags;
    final isSet = flags.at(active.replayStep ?? 0) != null;
    return Row(
      mainAxisSize: .min,
      children: [
        Semantics(
          identifier: 'corsair_replay_flag',
          child: RealmIconButton(
            key: const ValueKey('corsair_replay_flag'),
            tooltip: isSet ? 'Change this flag (M)' : 'Flag this step (M)',
            icon: Icon(
              isSet ? RealmIcons.flagFilled : RealmIcons.flag,
              color: isSet ? context.colors.brand : null,
            ),
            onPressed: () => unawaited(flagReplayStep(context, cubit)),
          ),
        ),
        // It is always here, so that nothing beside it moves.
        Semantics(
          identifier: 'corsair_replay_flags',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_replay_flags'),
            onPressed: flags.all.isEmpty
                ? null
                : () => unawaited(_showFlags(context, cubit)),
            child: const Text('Flags', semanticsLabel: 'All flags'),
          ),
        ),
      ],
    );
  }
}

/// The note of a flag, on top of the table.
class const ReplayFlagNote({required final String note, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: InkTheme(
      builder: (ink) => InkPlate(
        key: const ValueKey('corsair_replay_flag_note'),
        accent: InkColors.yellow,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              const Icon(
                RealmIcons.flagFilled,
                size: 20,
                color: InkColors.yellow,
              ),
              Flexible(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    note,
                    style: ink.texts.small.copyWith(
                      color: InkColors.white,
                      fontWeight: .w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class const _FlagDialog({required final ReplayFlag flag})
    extends StatefulWidget {
  @override
  State<_FlagDialog> createState() => _FlagDialogState();
}

class _FlagDialogState extends State<_FlagDialog> {
  late final _note = TextEditingController(text: widget.flag.note);
  late ReplayFlagStop _stop = widget.flag.stop;
  late num? _speed = widget.flag.speed;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _close(ReplayFlag? flag) => Navigator.of(context).pop((flag: flag));

  Widget _choices<T>(
    String title,
    List<(String, String, T)> choices, {
    required T chosen,
    required ValueChanged<T> onChosen,
  }) => Column(
    crossAxisAlignment: .stretch,
    spacing: 8,
    children: [
      Text(title),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (name, label, value) in choices)
            Semantics(
              identifier: 'corsair_flag_$name',
              child: RealmChip(
                key: ValueKey('corsair_flag_$name'),
                selected: chosen == value,
                onSelected: (_) => setState(() => onChosen(value)),
                child: Text(label),
              ),
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_flag_dialog'),
    maxWidth: 480,
    fillsWidth: true,
    title: Text('Flag at step ${widget.flag.step}'),
    content: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        _choices<ReplayFlagStop>(
          'When the replay gets here',
          [
            ('pause', 'Pause', .pause),
            ('wait', _wait, .wait),
            ('none', 'Play on', .none),
          ],
          chosen: _stop,
          onChosen: (stop) => _stop = stop,
        ),
        _choices<num?>(
          'Speed from here on',
          [
            ('speed_same', 'No change', null),
            for (final speed in [...TableCubit.replaySpeeds]..sort())
              ('speed_$speed', '${speed}x', speed),
          ],
          chosen: _speed,
          onChosen: (speed) => _speed = speed,
        ),
        Semantics(
          identifier: 'corsair_flag_note',
          child: RealmTextField(
            key: const ValueKey('corsair_flag_note'),
            controller: _note,
            label: 'Note to show on the table',
            maxLength: ReplayFlag.maxNoteLength,
            minLines: 2,
            maxLines: 4,
          ),
        ),
      ],
    ),
    actions: [
      Semantics(
        identifier: 'corsair_flag_remove',
        child: RealmButton.quiet(
          key: const ValueKey('corsair_flag_remove'),
          onPressed: () => _close(null),
          child: const Text('Remove flag'),
        ),
      ),
      Semantics(
        identifier: 'corsair_flag_cancel',
        child: RealmButton.quiet(
          key: const ValueKey('corsair_flag_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
      Semantics(
        identifier: 'corsair_flag_save',
        child: RealmButton(
          key: const ValueKey('corsair_flag_save'),
          onPressed: () => _close(
            ReplayFlag(
              step: widget.flag.step,
              stop: _stop,
              speed: _speed,
              note: _note.text.trim(),
            ),
          ),
          child: const Text('Save'),
        ),
      ),
    ],
  );
}

class const _FlagsDialog({required final List<(ReplayFlag, int turn)> flags})
    extends StatelessWidget {
  static String _about(ReplayFlag flag) => [
    switch (flag.stop) {
      .pause => 'Pause',
      .wait => _wait,
      .none => 'Play on',
    },
    if (flag.speed case final speed?) 'then ${speed}x',
    if (flag.note.isNotEmpty) '“${flag.note}”',
  ].join(' · ');

  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_flags_dialog'),
    title: const Text('Go to which flag?'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          for (final (flag, turn) in flags)
            Semantics(
              identifier: 'corsair_flags_${flag.step}',
              child: RealmTile(
                key: ValueKey('corsair_flags_${flag.step}'),
                padding: const .symmetric(horizontal: 8),
                leading: const Icon(RealmIcons.flagFilled),
                title: Text(
                  'Step ${flag.step} · '
                  '${turn == 0 ? 'before the first turn' : 'turn $turn'}',
                ),
                subtitle: Text(_about(flag)),
                onPressed: () => Navigator.of(context).pop((step: flag.step)),
              ),
            ),
        ],
      ),
    ),
    actions: [
      Semantics(
        identifier: 'corsair_flags_remove_all',
        child: RealmButton.quiet(
          key: const ValueKey('corsair_flags_remove_all'),
          onPressed: () => Navigator.of(context).pop((step: null)),
          child: const Text('Remove all'),
        ),
      ),
      Semantics(
        identifier: 'corsair_flags_close',
        child: RealmButton.quiet(
          key: const ValueKey('corsair_flags_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ),
    ],
  );
}
