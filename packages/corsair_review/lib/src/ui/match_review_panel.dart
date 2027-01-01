import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/match_review_cubit.dart';
import '../cubit/match_review_state.dart';
import 'chance_chart.dart';
import 'review_texts.dart';

/// Shows where the player at [seat] lost ground in [record], and what the bot
/// would have done instead. Expects a [MatchReviewCubit] above it.
class MatchReviewPanel extends StatefulWidget {
  /// Creates a [MatchReviewPanel].
  const MatchReviewPanel({
    required this.catalog,
    required this.record,
    required this.seat,
    required this.name,
    required this.step,
    required this.onSeek,
    super.key,
    this.onPlayFromHere,
    this.onPlayBothSides,
    this.isGoldfish = false,
    this.isCompact = false,
    this.isYou = false,
  });

  final CardCatalog catalog;
  final ReplayRecord record;
  final PlayerSeat seat;

  /// What the player is called.
  final String name;

  /// Whether that is who looks at it.
  final bool isYou;

  /// Who made the moves of [seat], in front of them.
  String get who => isYou ? 'You' : name;

  /// How many actions the table shows.
  final int step;

  /// Goes to another [step].
  final ValueChanged<int> onSeek;

  /// Lets the player try something else from [step] on against the bot, or
  /// `null` if the match is over there.
  final VoidCallback? onPlayFromHere;

  /// The same, but the player has both sides.
  final VoidCallback? onPlayBothSides;

  /// Whether the opponent only passes after [onPlayFromHere].
  final bool isGoldfish;

  /// Whether there is only room for a few lines.
  final bool isCompact;

  @override
  State<MatchReviewPanel> createState() => _MatchReviewPanelState();
}

class _MatchReviewPanelState extends State<MatchReviewPanel> {
  @override
  void initState() {
    super.initState();
    _review();
  }

  @override
  void didUpdateWidget(MatchReviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _review();
  }

  void _review() => unawaited(
    context.read<MatchReviewCubit>().review(
      widget.catalog,
      widget.record,
      widget.seat,
    ),
  );

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<MatchReviewCubit, MatchReviewState>(
        builder: (context, state) {
          // That of the match before, for a moment.
          final review =
              identical(state.record, widget.record) &&
                  state.seat == widget.seat
              ? state
              : MatchReviewState(record: widget.record, seat: widget.seat);
          return widget.isCompact
              ? _CompactReview(review: review, panel: widget)
              : _WideReview(review: review, panel: widget);
        },
      );
}

class const _WideReview({
  required final MatchReviewState review,
  required final MatchReviewPanel panel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final moments = review.moments;
    return ColoredBox(
      key: const ValueKey('corsair_review_panel'),
      color: context.colors.surface,
      child: ListView(
        padding: const .all(16),
        children: [
          Semantics(
            header: true,
            child: Text('Match review: ${panel.name}', style: texts.name),
          ),
          const SizedBox(height: 4),
          Text(_about, style: texts.small),
          const SizedBox(height: 12),
          _Progress(review: review, panel: panel),
          if (review.hasMoves)
            ChanceChart(
              moves: review.moves,
              moments: moments,
              step: panel.step,
              steps: panel.record.actions.length,
              onSeek: panel.onSeek,
              checkpoints: panel.record.checkpoints,
            ),
          const SizedBox(height: 12),
          _Verdict(review: review, panel: panel),
          const SizedBox(height: 8),
          Text('Play from here:', style: texts.label),
          const SizedBox(height: 4),
          _PlayFromHere(panel: panel),
          const SizedBox(height: 16),
          if (moments.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('What cost the most', style: texts.name),
                  ),
                ),
                ..._momentButtons(review, panel),
              ],
            ),
            Text(
              'The moves, and the chance to win after each.',
              style: texts.small,
            ),
            const SizedBox(height: 4),
            for (final moment in moments)
              Padding(
                padding: const .only(top: 6),
                child: _MomentTile(
                  moment: moment,
                  who: panel.who,
                  isShown: moment.step == panel.step,
                  onPressed: () => panel.onSeek(moment.step),
                ),
              ),
          ],
          if (review.progress == .done && review.moves.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              moments.isEmpty
                  ? 'The bot found nothing clearly better in '
                        '${decisions(review.moves.length)}. Well played!'
                  : 'In ${review.agreed} of ${decisions(review.moves.length)} '
                        'the bot found nothing clearly better.',
              key: const ValueKey('corsair_review_summary'),
              style: texts.small,
            ),
          ],
        ],
      ),
    );
  }
}

const _about =
    'What the strongest bot thinks. It guesses the hidden cards and can be '
    'wrong, so take its moves as ideas.';

/// For phones, above the buttons of the replay.
class const _CompactReview({
  required final MatchReviewState review,
  required final MatchReviewPanel panel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final moments = review.moments;
    return Semantics(
      container: true,
      label: 'Match review',
      child: Column(
        key: const ValueKey('corsair_review_panel'),
        crossAxisAlignment: .stretch,
        mainAxisSize: .min,
        spacing: 4,
        children: [
          _Progress(review: review, panel: panel),
          if (review.hasMoves)
            Row(
              children: [
                Expanded(
                  child: Text(switch (moments.length) {
                    0 when review.progress == .working =>
                      'Looking for better moves',
                    0 when review.progress == .failed =>
                      'Nothing clearly better so far',
                    0 => 'The bot found nothing clearly better',
                    1 => '1 moment to look at',
                    final count => '$count moments to look at',
                  }, style: context.texts.label),
                ),
                if (moments.isNotEmpty) ..._momentButtons(review, panel),
              ],
            ),
          _Verdict(review: review, panel: panel),
          _PlayFromHere(panel: panel),
        ],
      ),
    );
  }
}

List<Widget> _momentButtons(MatchReviewState review, MatchReviewPanel panel) {
  final before = review.moments.where((m) => m.step < panel.step).lastOrNull;
  final after = review.moments.where((m) => m.step > panel.step).firstOrNull;
  return [
    for (final (moment, name, tooltip, icon) in [
      (before, 'previous', 'Previous moment', RealmIcons.chevronLeft),
      (after, 'next', 'Next moment', RealmIcons.chevronRight),
    ])
      Semantics(
        identifier: 'corsair_review_$name',
        child: RealmIconButton(
          key: ValueKey('corsair_review_$name'),
          tooltip: tooltip,
          icon: Icon(icon),
          onPressed: moment == null ? null : () => panel.onSeek(moment.step),
        ),
      ),
  ];
}

class const _Progress({
  required final MatchReviewState review,
  required final MatchReviewPanel panel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final MatchReviewState(:progress, :total, :moves) = review;
    return switch (progress) {
      .done when review.isEmpty => Text(
        'There was nothing to decide in this match.',
        style: context.texts.small,
      ),
      .done => const SizedBox.shrink(),
      .failed => Column(
        key: const ValueKey('corsair_review_failed'),
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Text(
            'The review stopped because of a mistake in the app. The replay '
            'still works.',
            style: context.texts.small,
          ),
          NamedButton(
            name: 'corsair_review_again',
            onPressed: () => unawaited(
              context.read<MatchReviewCubit>().review(
                panel.catalog,
                panel.record,
                panel.seat,
                again: true,
              ),
            ),
            label: 'Try Again',
          ),
        ],
      ),
      .working => Padding(
        padding: const .only(bottom: 12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 6,
          children: [
            Text(
              total == null
                  ? 'Getting ready'
                  : '${moves.length} of ${decisions(total)} reviewed',
              style: context.texts.tiny,
            ),
            RealmProgressBar(
              value: total == null || total == 0 ? null : moves.length / total,
              semanticsLabel: 'Reviewing the match',
            ),
          ],
        ),
      ),
    };
  }
}

/// Goes on from the step that is shown, against whom the player likes.
class const _PlayFromHere({required final MatchReviewPanel panel})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    crossAxisAlignment: .center,
    children: [
      if (panel.isCompact) Text('Play from here:', style: context.texts.label),
      for (final (id, label, hint, icon, onPressed) in [
        (
          'corsair_review_play_from_here',
          panel.isGoldfish ? 'Vs Goldfish' : 'Vs Bot',
          panel.isGoldfish
              ? 'Play from here, and the opponent only passes'
              : 'Play from here against the bot',
          RealmIcons.robot,
          panel.onPlayFromHere,
        ),
        (
          'corsair_review_play_both_sides',
          'Both Sides',
          'Play both sides from here',
          RealmIcons.arrowsDownUp,
          panel.onPlayBothSides,
        ),
      ])
        Semantics(
          identifier: id,
          hint: hint,
          child: RealmButton.soft(
            key: ValueKey(id),
            onPressed: onPressed,
            icon: Icon(icon),
            child: Text(label),
          ),
        ),
    ],
  );
}

/// What the bot thinks of the decision that the table shows.
class const _Verdict({
  required final MatchReviewState review,
  required final MatchReviewPanel panel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final move = review.at(panel.step);
    if (move == null) {
      return const SizedBox.shrink();
    }
    final better = move.better;
    final color = better == null ? colors.onLeafSoft : colors.onEmberSoft;
    final text = texts.small.copyWith(color: color);
    Widget line(String who, String what, double chance) =>
        _MoveLine(who: who, what: what, chance: chance, color: color);
    return DecoratedBox(
      key: const ValueKey('corsair_review_verdict'),
      decoration: BoxDecoration(
        color: better == null ? colors.leafSoft : colors.emberSoft,
        borderRadius: .circular(12),
      ),
      child: Padding(
        padding: const .all(12),
        child: RealmSelectionArea(
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 6,
            children: [
              line(panel.who, move.played, move.chance),
              if (better != null)
                line('Bot', better, move.betterChance!)
              else
                Text('The bot found nothing clearly better.', style: text),
              if (move.winMissed != null)
                Text(
                  'The attacks of this turn could have won the match.',
                  style: text.copyWith(fontWeight: .w700),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One move: who made it, what it was, and how likely that player won after it.
class const _MoveLine({
  required final String who,
  required final String what,
  required final double chance,
  final Color? color,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return Row(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$who: ',
                  style: const TextStyle(fontWeight: .w700),
                ),
                TextSpan(text: sentence(what)),
              ],
            ),
            style: texts.small.copyWith(color: color),
          ),
        ),
        Text(percentText(chance), style: texts.name.copyWith(color: color)),
      ],
    );
  }
}

class const _MomentTile({
  required final ReviewedMove moment,

  /// See [MatchReviewPanel.who].
  required final String who,
  required final bool isShown,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Semantics(
      identifier: 'corsair_review_moment_${moment.step}',
      child: DecoratedBox(
        decoration: RealmStyle.of(context).plate(
          .small,
          line: isShown ? colors.brand : colors.line,
          color: isShown ? colors.brandSoft : null,
        ),
        child: RealmPressable(
          key: ValueKey('corsair_review_moment_${moment.step}'),
          onPressed: onPressed,
          selected: isShown,
          part: .small,
          child: Padding(
            padding: const .symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 2,
              children: [
                Text(
                  'Turn ${moment.turn}'
                  '${moment.winMissed == null ? '' : ' · missed win'}',
                  style: texts.label,
                ),
                _MoveLine(who: who, what: moment.played, chance: moment.chance),
                _MoveLine(
                  who: 'Bot',
                  what: moment.better!,
                  chance: moment.betterChance!,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
