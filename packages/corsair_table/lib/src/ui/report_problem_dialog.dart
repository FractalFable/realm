import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart' as device;
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';

/// Saves a text as a file on this device, or returns `false`.
typedef SaveFile = bool Function({
  required String name,
  required String text,
  required String type,
});

/// Lets the player say what is wrong with the match at [cubit]'s table.
///
/// A solo or goldfish match becomes a file with its private log. The log of an
/// online match is on the server, so there the player gets a text that says
/// which match it was, without any hidden card.
Future<void> showReportProblemDialog(
  BuildContext context, {
  required TableCubit cubit,
  SaveFile saveFile = device.saveTextFile,
}) => showRealmDialog<void>(
  context: context,
  builder: (_) => _ReportProblemDialog(cubit: cubit, saveFile: saveFile),
);

/// Marks what the player sees at [cubit]'s table for a later report, and says so.
void markMoment(BuildContext context, TableCubit cubit) {
  if (cubit.canMarkMoment) {
    RealmToasts.of(context).show(
      cubit.markMoment()
          ? 'Marked for your report.'
          : 'This match has no room for more marks.',
    );
  }
}

/// Says where the player marked something, or `null`.
String? _marksText(List<MatchMark> marks) {
  if (marks.isEmpty) return null;
  // Turn 0 is before the first one.
  final turns = {
    for (final mark in marks)
      if (mark.turn case final turn? when turn > 0) turn,
  };
  return 'You marked ${marks.length == 1 ? '1 moment' : '${marks.length} moments'}'
      '${turns.isEmpty ? '' : ', in turn ${turns.join(', ')}'}.';
}

class _ReportProblemDialog extends StatefulWidget {
  const _ReportProblemDialog({required this.cubit, required this.saveFile});

  final TableCubit cubit;
  final SaveFile saveFile;

  @override
  State<_ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<_ReportProblemDialog> {
  final _note = TextEditingController();

  late final MatchRecord? _log = widget.cubit.matchLog();
  late final List<String> _kept = widget.cubit.matchLogIds;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      _close(message);
    }
  }

  void _close(String message) {
    RealmToasts.of(context).show(message);
    Navigator.of(context).pop();
  }

  /// Saves [json], or copies it where files cannot be saved.
  void _save(String name, Map<String, Object?> json) {
    final text = const JsonEncoder.withIndent(' ').convert(json);
    final now = DateTime.now().toIso8601String();
    final file =
        '$name-${now.substring(0, 16).replaceAll(RegExp('[T:]'), '-')}.json';
    if (widget.saveFile(name: file, text: text, type: 'application/json')) {
      _close('Saved as $file');
    } else {
      unawaited(_copy(text, 'Copied. Paste it into your report.'));
    }
  }

  void _report() {
    final note = _note.text.trim();
    final log = widget.cubit.matchLog(note: note.isEmpty ? null : note);
    if (log != null) {
      _save('corsair-match', log.toJson());
    } else if (widget.cubit.state case final TableActive table) {
      final state = table.projectedState;
      unawaited(
        _copy(
          'Match ${state.matchId}, turn ${state.turnNumber}, '
              'after action ${state.sequence}'
              '${note.isEmpty ? '' : '\n$note'}',
          'Copied. Send it to whoever runs this server.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLocal = _log != null;
    return RealmDialog(
      key: const ValueKey('corsair_report_dialog'),
      title: const Text('Report a problem'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Text(
              isLocal
                  ? 'You get a file with everything that happened in this '
                        'match. Attach it to your report. It also names the '
                        "cards in your opponent's hand, so don't open it if "
                        'you want to play on.'
                  : 'You get a text that says which match this is. Send it to '
                        'whoever runs this server, who can look into it.',
            ),
            if (_marksText(widget.cubit.marks) case final text?)
              Text(text, key: const ValueKey('corsair_report_marks')),
            Semantics(
              identifier: 'corsair_report_note',
              child: RealmTextField(
                key: const ValueKey('corsair_report_note'),
                controller: _note,
                label: 'What went wrong?',
                minLines: 3,
                maxLines: 6,
              ),
            ),
            if (_kept.any((id) => id != _log?.id))
              Align(
                alignment: .centerLeft,
                child: Semantics(
                  identifier: 'corsair_report_all',
                  child: RealmButton.quiet(
                    key: const ValueKey('corsair_report_all'),
                    icon: const Icon(RealmIcons.download),
                    onPressed: () => _save(
                      'corsair-matches',
                      matchLogsToJson(widget.cubit.loadMatchLogs()),
                    ),
                    child: Text(
                      _kept.length == 1
                          ? 'Save the last match'
                          : 'Save the last ${_kept.length} matches',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        RealmButton.quiet(
          key: const ValueKey('corsair_report_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        Semantics(
          identifier: 'corsair_report_save',
          child: RealmButton(
            key: const ValueKey('corsair_report_save'),
            onPressed: _report,
            child: Text(isLocal ? 'Save file' : 'Copy text'),
          ),
        ),
      ],
    );
  }
}
