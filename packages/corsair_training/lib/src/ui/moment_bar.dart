import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/moment_cubit.dart';

/// Above the table: what the player did at this moment, and how their new move
/// compares. Needs a [MomentCubit] above it.
class const MomentBar({
  /// Such as `3 of 12`.
  required final String place,

  /// The words of the game, for the title of the habit.
  required final GameWords words,

  /// Goes back to the moment.
  required final VoidCallback onAgain,

  /// Opens the next moment, or `null` after the last one.
  required final VoidCallback? onNext,

  /// Goes back to the list.
  required final VoidCallback onLeave,
  super.key,
}) extends StatefulWidget {
  @override
  State<MomentBar> createState() => _MomentBarState();
}

class _MomentBarState extends State<MomentBar> {
  bool _showsIdea = false;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<MomentCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final state = cubit.state;
    final move = cubit.moment.move;
    final match = 'in the match: ${move.played}, ${percentText(move.chance)}';
    final (color, title, detail) = switch (state) {
      MomentOpen() => (
        colors.ink,
        'Find a better move',
        '${cubit.moment.habit.title(widget.words)}, $match. There was '
            '${percentText(move.betterChance!)} to get.',
      ),
      MomentJudging() => (
        colors.ink,
        'The bot looks at your move',
        'You can play on meanwhile.',
      ),
      MomentUnjudged() => (
        colors.ink,
        'No verdict',
        'The bot could not look at this move because of a mistake in the app.',
      ),
      MomentJudged(:final before, :final now, isSolved: true) => (
        colors.leaf,
        'Well found: ${percentText(now.chance)}',
        'You: ${now.played}. The bot knows nothing clearly better. It was '
            '${percentText(before.chance)} in the match.',
      ),
      MomentJudged(:final before, :final now, :final isSame, :final isBetter) =>
        (
          colors.ember,
          isSame
              ? 'The same as in the match: ${percentText(now.chance)}'
              : isBetter
              ? 'Better, but there is more: ${percentText(now.chance)}'
              : 'Not better yet: ${percentText(now.chance)}',
          'You: ${now.played}. It was ${percentText(before.chance)} in the '
              'match${switch (now.betterChance) {
                final best? => ', and the bot sees ${percentText(best)}',
                // The player gave up where there was little left to win.
                null => '',
              }}.',
        ),
    };
    final idea = switch (state) {
      MomentJudged(:final before) => before.better ?? move.better!,
      _ => move.better!,
    };
    final hasMoved = state is! MomentOpen;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      // On a small screen with large text, the table needs room, too.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.45,
        ),
        child: SingleChildScrollView(
          padding: const .fromLTRB(4, 6, 12, 6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final isWide = constraints.maxWidth >= 900 * scale;
              final text = Semantics(
                liveRegion: true,
                child: Column(
                  key: const ValueKey('corsair_moment_text'),
                  crossAxisAlignment: .stretch,
                  mainAxisSize: .min,
                  children: [
                    Text(title, style: texts.name.copyWith(color: color)),
                    Text(detail, style: texts.small),
                    if (_showsIdea)
                      Text(
                        'The bot would $idea.',
                        key: const ValueKey('corsair_moment_idea_text'),
                        style: texts.label,
                      ),
                  ],
                ),
              );
              final buttons = Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: .center,
                children: [
                  if (!_showsIdea)
                    NamedButton(
                      name: 'corsair_moment_idea',
                      kind: RealmButton.quiet,
                      onPressed: () => setState(() => _showsIdea = true),
                      icon: RealmIcons.eye,
                      label: 'Show Idea',
                    ),
                  NamedButton(
                    name: 'corsair_moment_again',
                    onPressed: hasMoved ? widget.onAgain : null,
                    icon: RealmIcons.arrowCounterClockwise,
                    label: 'Try Again',
                  ),
                  NamedButton(
                    name: 'corsair_moment_next',
                    kind: state is MomentJudged && state.isSolved
                        ? RealmButton.new
                        : RealmButton.soft,
                    onPressed: widget.onNext ?? widget.onLeave,
                    icon: widget.onNext == null
                        ? RealmIcons.listChecks
                        : RealmIcons.arrowRight,
                    label: widget.onNext == null
                        ? 'To the List'
                        : 'Next Moment',
                  ),
                  Text(widget.place, style: texts.small),
                ],
              );
              final leave = named(
                'corsair_moment_leave',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: 'Back to your weak spots',
                  onPressed: widget.onLeave,
                  icon: const Icon(RealmIcons.close),
                ),
              );
              return isWide
                  ? Row(
                      spacing: 12,
                      children: [
                        leave,
                        Expanded(child: text),
                        buttons,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      children: [
                        Row(
                          crossAxisAlignment: .start,
                          children: [
                            leave,
                            Expanded(child: text),
                          ],
                        ),
                        Padding(padding: const .only(left: 8), child: buttons),
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }
}
