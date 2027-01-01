import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

/// The moments of a training, and which one is open.
typedef Practice = ({List<Moment> moments, int index});

/// The table at a moment of an old match, with a bar that judges what the player
/// does there now. Give it another key for another moment.
class PracticePage extends StatefulWidget {
  const PracticePage({
    required this.practice,
    required this.matches,
    required this.store,
    required this.openReviewer,
    required this.onOpen,
    required this.onLeave,
    required this.tableBuilder,
    super.key,
  });

  final Practice practice;
  final PlayedMatches matches;
  final FindingsStore store;
  final OpenMoveReviewer openReviewer;

  /// Opens another moment of the same training.
  final ValueChanged<Practice> onOpen;
  final VoidCallback onLeave;

  /// Builds the table, which begins at a step of a match.
  final Widget Function(MatchRecord match, int step) tableBuilder;

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  late final Moment _moment = widget.practice.moments[widget.practice.index];
  late final CardCatalog _catalog = context.read<TableCubit>().catalog;

  /// `null` if it goes another way with the cards and rules of today.
  late final MatchRecord? _match = _load();

  MatchRecord? _load() {
    try {
      final match = widget.matches.load(_moment.match.id);
      return match != null && match.goesTheSameWith(_catalog) ? match : null;
      // An old match may do what the rules of now never expect.
    } on Object catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:moments, :index) = widget.practice;
    final onNext = index + 1 < moments.length
        ? () => widget.onOpen((moments: moments, index: index + 1))
        : null;
    final match = _match;
    if (match == null) return _Gone(onNext: onNext, onLeave: widget.onLeave);
    return BlocProvider(
      create: (_) => MomentCubit(
        moment: _moment,
        match: match.record,
        reviewer: widget.openReviewer(_catalog),
        store: widget.store,
      ),
      child: Builder(
        builder: (context) => BlocListener<TableCubit, TableState>(
          listener: (context, state) {
            // In the review, nobody plays.
            if (state case TableActive(isTry: true, :final triedFrom)) {
              final record = context.read<TableCubit>().localReplayRecord;
              if (record != null) {
                // From the review, they can go on from another step, too, and
                // that says nothing about this moment.
                final isHere = triedFrom == _moment.move.step;
                unawaited(
                  context.read<MomentCubit>().played(
                    isHere ? record.actions : const [],
                  ),
                );
              }
            }
          },
          child: Column(
            children: [
              SafeArea(
                bottom: false,
                child: MomentBar(
                  place: '${index + 1} of ${moments.length}',
                  words: _catalog.words,
                  onAgain: () => unawaited(
                    context.read<TableCubit>().tryPlayedMatch(
                      match,
                      _moment.move.step,
                    ),
                  ),
                  onNext: onNext,
                  onLeave: widget.onLeave,
                ),
              ),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: widget.tableBuilder(match, _moment.move.step),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Instead of a match that cannot be played again.
class const _Gone({
  required final VoidCallback? onNext,
  required final VoidCallback onLeave,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmPage(
    child: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const .all(16),
          child: Column(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              Text(
                'This moment cannot be played again, because the match is gone '
                'or its cards or rules have changed since.',
                key: const ValueKey('corsair_moment_gone'),
                textAlign: .center,
                style: context.texts.body,
              ),
              if (onNext != null)
                RealmButton(
                  key: const ValueKey('corsair_moment_gone_next'),
                  onPressed: onNext,
                  child: const Text('Next Moment'),
                ),
              RealmButton.quiet(
                key: const ValueKey('corsair_moment_gone_leave'),
                onPressed: onLeave,
                child: const Text('Back to Your Weak Spots'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
