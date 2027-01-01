import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../checkpoint_dialog.dart';
import '../replay_flags.dart';

class ReplayDock extends StatelessWidget {
  const ReplayDock({
    required this.active,
    required this.compact,
    required this.onWatchView,
    this.review,
    super.key,
  });

  /// Leaves only the cards on the page.
  final VoidCallback onWatchView;

  /// Above everything else, or below the buttons where they would not fit.
  final Widget? review;

  final TableActive active;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cubit = context.read<TableCubit>();
    final step = active.replayStep ?? 0;
    final total = active.replayTotalSteps ?? 0;
    final goesOn = active.replayGoesOn;
    final side = cubit.isWatchingBots ? 'Bot' : 'Player';
    final viewer = active.projectedState.viewer;
    final isShort = review != null && MediaQuery.sizeOf(context).height < 500;

    return ColoredBox(
      key: const ValueKey('corsair_replay_bar'),
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.line)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 16,
            vertical: 8,
          ),
          child: Column(
            crossAxisAlignment: .stretch,
            mainAxisSize: .min,
            spacing: 8,
            children: [
              if (!isShort) ?review,
              if (total > 0)
                Semantics(
                  identifier: 'corsair_replay_slider',
                  child: RealmSlider(
                    key: const ValueKey('corsair_replay_slider'),
                    label: 'Step',
                    value: step.clamp(0, total),
                    max: total,
                    onChanged: cubit.seekReplay,
                    marks: [
                      for (final flag in active.replayFlags.all) flag.step,
                    ],
                  ),
                ),
              Wrap(
                alignment: .spaceBetween,
                crossAxisAlignment: .center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Wrap(
                    crossAxisAlignment: .center,
                    children: [
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_start'),
                        tooltip: 'First Step',
                        icon: const Icon(RealmIcons.skipBack),
                        onPressed: step > 0 ? () => cubit.seekReplay(0) : null,
                      ),
                      Semantics(
                        identifier: 'corsair_replay_prev_turn',
                        child: RealmButton.quiet(
                          key: const ValueKey('corsair_replay_prev_turn'),
                          onPressed: step > 0
                              ? () => cubit.stepReplayTurn(isBack: true)
                              : null,
                          child: const Text(
                            '« Turn',
                            semanticsLabel: 'Previous Turn',
                          ),
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_prev'),
                        tooltip: 'Previous Step',
                        icon: const Icon(RealmIcons.chevronLeft),
                        onPressed: step > 0 ? () => cubit.stepReplay(-1) : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          // Nobody knows yet how many there will be.
                          goesOn ? 'Step $step' : 'Step $step / $total',
                          key: const ValueKey('corsair_replay_step_label'),
                          style: context.texts.label,
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_next'),
                        tooltip: 'Next Step',
                        icon: const Icon(RealmIcons.chevronRight),
                        onPressed: step < total || goesOn
                            ? () => cubit.stepReplay(1)
                            : null,
                      ),
                      Semantics(
                        identifier: 'corsair_replay_next_turn',
                        child: RealmButton.quiet(
                          key: const ValueKey('corsair_replay_next_turn'),
                          onPressed: step < total || goesOn
                              ? cubit.stepReplayTurn
                              : null,
                          child: const Text(
                            'Turn »',
                            semanticsLabel: 'Next Turn',
                          ),
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_end'),
                        tooltip: 'Last Step',
                        icon: const Icon(RealmIcons.skipForward),
                        onPressed: step < total
                            ? () => cubit.seekReplay(total)
                            : null,
                      ),
                      PlayPauseButton(active: active),
                      Semantics(
                        identifier: 'corsair_replay_speed',
                        child: RealmChip.action(
                          key: const ValueKey('corsair_replay_speed'),
                          tooltip: 'Playback speed',
                          onPressed: cubit.toggleReplaySpeed,
                          child: Text('${active.replaySpeed}x'),
                        ),
                      ),
                      ReplayFlagButtons(active: active),
                      WatchViewButton(isOn: false, onPressed: onWatchView),
                      if (active.replayRecord?.checkpoints.isNotEmpty ?? false)
                        Semantics(
                          identifier: 'corsair_replay_checkpoints',
                          child: RealmIconButton(
                            key: const ValueKey('corsair_replay_checkpoints'),
                            tooltip: 'Go to a checkpoint',
                            icon: const Icon(RealmIcons.flagPennant),
                            onPressed: () => unawaited(
                              showReplayCheckpoints(context, cubit),
                            ),
                          ),
                        ),
                      if (active.replayRecord case final record?)
                        Semantics(
                          identifier: 'corsair_replay_copy_json',
                          child: RealmIconButton(
                            key: const ValueKey('corsair_replay_copy_json'),
                            tooltip: 'Copy Replay JSON',
                            icon: const Icon(RealmIcons.copy),
                            onPressed: () => unawaited(
                              _copyReplayRecordJson(context, record),
                            ),
                          ),
                        ),
                      Semantics(
                        identifier: 'corsair_replay_import_json',
                        child: RealmIconButton(
                          key: const ValueKey('corsair_replay_import_json'),
                          tooltip: 'Import Replay JSON',
                          icon: const Icon(RealmIcons.fileArrowUp),
                          onPressed: () =>
                              unawaited(openImportReplayDialog(context, cubit)),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (name, label, role, isOpen) in [
                        ('p1', '$side 1', ViewerRole.p1, false),
                        ('p2', '$side 2', ViewerRole.p2, false),
                        ('spectator', 'Spectator', ViewerRole.spectator, false),
                        ('both', 'Both Hands', ViewerRole.spectator, true),
                      ])
                        Semantics(
                          identifier: 'corsair_replay_viewer_$name',
                          child: RealmChip(
                            key: ValueKey('corsair_replay_viewer_$name'),
                            selected:
                                viewer == role && active.hasOpenHands == isOpen,
                            onSelected: (_) =>
                                cubit.setReplayViewer(role, openHands: isOpen),
                            child: Text(label),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (isShort) ?review,
            ],
          ),
        ),
      ),
    );
  }
}

/// Plays or pauses the replay [active].
class const PlayPauseButton({required final TableActive active, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_replay_play_pause',
    child: RealmIconButton(
      key: const ValueKey('corsair_replay_play_pause'),
      tooltip: active.replayPlaying ? 'Pause Replay' : 'Play Replay',
      icon: Icon(active.replayPlaying ? RealmIcons.pause : RealmIcons.play),
      onPressed: (active.replayTotalSteps ?? 0) > 0 || active.replayGoesOn
          ? context.read<TableCubit>().toggleReplayAutoPlay
          : null,
    ),
  );
}

/// The button that begins or ends the view with only the cards.
class const WatchViewButton({
  required final bool isOn,
  required final VoidCallback onPressed,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final id = isOn ? 'corsair_watch_view_close' : 'corsair_watch_view';
    return Semantics(
      identifier: id,
      child: RealmIconButton(
        key: ValueKey(id),
        tooltip: isOn ? 'Show the controls (F)' : 'Full screen (F)',
        icon: Icon(isOn ? RealmIcons.cornersIn : RealmIcons.cornersOut),
        onPressed: onPressed,
      ),
    );
  }
}

Future<void> copyLocalReplayJson(BuildContext context, TableCubit cubit) async {
  final record = cubit.buildLocalReplay();
  if (record == null) {
    return;
  }
  await _copyReplayRecordJson(context, record);
}

Future<void> _copyReplayRecordJson(
  BuildContext context,
  ReplayRecord record,
) async {
  await Clipboard.setData(ClipboardData(text: jsonEncode(record.toJson())));
  if (!context.mounted) {
    return;
  }
  RealmToasts.of(context).show('Replay JSON copied');
}

({ReplayRecord? record, MatchRecord? log, String? error})
_parseAndValidateReplayJson(String raw, CardCatalog catalog) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (
      record: null,
      log: null,
      error: 'Paste a Replay JSON payload first.',
    );
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid JSON syntax: ${error.message}',
    );
  }
  if (decoded is! Map) {
    return (
      record: null,
      log: null,
      error: 'Replay JSON root must be a JSON object.',
    );
  }
  final jsonMap = <String, Object?>{
    for (final entry in decoded.entries) entry.key.toString(): entry.value,
  };
  final ReplayRecord record;
  MatchRecord? log;
  try {
    // A match log has the replay inside. Of several, this takes the newest.
    log = jsonMap['format'] is String ? matchLogsFromJson(jsonMap).last : null;
    record = log?.replay ?? ReplayRecord.fromJson(jsonMap);
  } on FormatException catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay payload: ${error.message}',
    );
    // ReplayRecord.fromJson may throw ArgumentError on invalid values.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay payload: ${error.message ?? error}',
    );
    // ReplayRecord.fromJson may throw StateError on missing required state.
    // ignore: avoid_catching_errors
  } on StateError catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay payload: ${error.message}',
    );
    // Malformed nested fields may throw TypeError during map decoding.
    // ignore: avoid_catching_errors
  } on TypeError catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay field type: $error',
    );
  }
  return switch (replayToStep(catalog, record, record.actions.length)) {
    EngineErr(:final error) => (
      record: null,
      log: null,
      error:
          'Replay is incompatible with the active card catalog: '
          '${error.message}',
    ),
    EngineOk() => (record: record, log: log, error: null),
  };
}

Future<void> openImportReplayDialog(
  BuildContext context,
  TableCubit cubit,
) async {
  final chosen = await showRealmDialog<(ReplayRecord, MatchRecord?)>(
    context: context,
    builder: (_) => _ImportReplayDialog(catalog: cubit.catalog),
  );
  if (chosen == null || !context.mounted) {
    return;
  }
  RealmToasts.of(context).clear();
  // A match that was copied on a device is one of its player, who is the first.
  final (record, log) = chosen;
  await (log == null
      ? cubit.loadReplay(record: record, viewer: .p1)
      : cubit.loadPlayedMatch(log));
}

class _ImportReplayDialog extends StatefulWidget {
  const _ImportReplayDialog({required this.catalog});

  final CardCatalog catalog;

  @override
  State<_ImportReplayDialog> createState() => _ImportReplayDialogState();
}

class _ImportReplayDialogState extends State<_ImportReplayDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final result = _parseAndValidateReplayJson(
      _controller.text,
      widget.catalog,
    );
    if (result.record case final record?) {
      Navigator.of(context).pop((record, result.log));
    } else {
      setState(() => _error = result.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RealmDialog(
      key: const ValueKey('corsair_import_replay_dialog'),
      title: const Text('Import Replay JSON'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 10,
          children: [
            const Text(
              'Paste a Replay JSON copied from a finished match, or the text of '
              'a match log.',
            ),
            Semantics(
              identifier: 'corsair_import_replay_field',
              child: RealmTextField(
                key: const ValueKey('corsair_import_replay_field'),
                controller: _controller,
                minLines: 4,
                maxLines: 8,
                hint: '{"matchId": "...", "packVersion": "...", ...}',
              ),
            ),
            if (_error case final message?)
              Text(
                message,
                key: const ValueKey('corsair_import_replay_error'),
                style: context.texts.small.copyWith(color: colors.danger),
              ),
          ],
        ),
      ),
      actions: [
        RealmButton.quiet(
          key: const ValueKey('corsair_import_replay_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        Semantics(
          identifier: 'corsair_import_replay_submit',
          child: RealmButton(
            key: const ValueKey('corsair_import_replay_submit'),
            onPressed: _submit,
            child: const Text('Load Replay'),
          ),
        ),
      ],
    );
  }
}
