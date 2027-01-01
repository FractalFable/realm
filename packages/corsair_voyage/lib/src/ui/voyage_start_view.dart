import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import '../cubit/voyage_state.dart';
import 'voyage_card_picker.dart';
import 'voyage_parts.dart';

/// Explains the voyage and lets the player choose a Leader.
class VoyageStartView extends StatelessWidget {
  /// Creates a [VoyageStartView].
  const VoyageStartView({
    required this.cubit,
    required this.state,
    required this.cardBuilder,
    super.key,
  });

  /// Starts the voyage.
  final VoyageCubit cubit;

  /// Whom the player can choose.
  final VoyageChoosing state;

  /// Draws the Leaders.
  final VoyageCardBuilder cardBuilder;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text('Set out on a voyage', style: context.texts.title),
      ),
      Text(
        '${state.isSurvival ? 'Set out with a small, weak deck and see how far '
                  'it takes you. One sea follows the other until you have lost '
                  'your last life.' : 'Cross three seas with a small, weak deck '
                  'and make it a great one.'} '
        'Every fight brings gold and new cards. Markets, harbors, and '
        'treasures make your cards stronger than they were ever printed. '
        'Your opponents grow, too. You have '
        '${VoyageEngine.livesOn(state.level)} lives, and each lost fight '
        'costs one.',
      ),
      if (!state.isSaved)
        const RealmTag(
          key: ValueKey('corsair_voyage_not_saved'),
          tone: .bad,
          icon: Icon(RealmIcons.warning),
          child: Text(
            'This device has no room to keep your levels and Leaders. They are '
            'lost when you close the page.',
          ),
        ),
      if (state.replacesRun)
        const RealmTag(
          key: ValueKey('corsair_voyage_replaces'),
          tone: .attention,
          icon: Icon(RealmIcons.warning),
          child: Text(
            'Your last voyage needs cards that are not loaded now. A new one '
            'replaces it.',
          ),
        ),
      _Kind(cubit: cubit, state: state),
      _Level(cubit: cubit, state: state),
      VoyageSection(
        icon: RealmIcons.compass,
        title: 'Who leads your crew?',
        children: [
          VoyageGrid(
            children: [
              for (final (index, leader) in state.leaders.indexed)
                _leader(leader, 'corsair_voyage_start_$index'),
            ],
          ),
          if (state.others.isNotEmpty)
            NamedButton(
              name: 'corsair_voyage_any_leader',
              label: 'Choose Any ${cubit.engine.base.words.leader}',
              icon: RealmIcons.cards,
              kind: RealmButton.soft,
              onPressed: () => unawaited(
                chooseLeader(context, cubit, state.others, cardBuilder),
              ),
            ),
        ],
      ),
      if (state.beaten.isNotEmpty)
        VoyageSection(
          key: const ValueKey('corsair_voyage_beaten'),
          icon: RealmIcons.castleTurret,
          title: 'You have beaten them. Now they sail with you.',
          children: [
            VoyageGrid(
              children: [
                for (final leader in state.beaten)
                  _leader(leader, 'corsair_voyage_start_${leader.id}'),
              ],
            ),
          ],
        ),
    ],
  );

  Widget _leader(CardDefinition leader, String name) => VoyageCard(
    picture: cardBuilder(leader),
    button: NamedButton(
      name: name,
      label: 'Set Sail',
      kind: RealmButton.new,
      onPressed: () => cubit.start(leader.id),
    ),
  );
}

/// Whether the voyage ends after three seas.
class _Kind extends StatelessWidget {
  const _Kind({required this.cubit, required this.state});

  final VoyageCubit cubit;
  final VoyageChoosing state;

  @override
  Widget build(BuildContext context) {
    final best = state.survived[state.level];
    return VoyageSection(
      icon: RealmIcons.sailboat,
      title: 'How far do you sail?',
      children: [
        // Only as wide as its words.
        Align(
          alignment: .centerLeft,
          child: RealmSegments<bool>(
            selected: state.isSurvival,
            onSelected: (isSurvival) =>
                cubit.chooseSurvival(isSurvival: isSurvival),
            segments: const [
              RealmSegment(
                value: false,
                key: ValueKey('corsair_voyage_three_seas'),
                identifier: 'corsair_voyage_three_seas',
                child: Text('Three Seas'),
              ),
              RealmSegment(
                value: true,
                key: ValueKey('corsair_voyage_survival'),
                identifier: 'corsair_voyage_survival',
                child: Text('Survival Run'),
              ),
            ],
          ),
        ),
        if (state.isSurvival) ...[
          const Text(
            'From sea 4 on, all opponents get stronger with each sea, without '
            'an end. What counts is how many fights you win.',
          ),
          Text(
            best == null
                ? 'You have no record on level ${state.level} yet.'
                : 'Your record on level ${state.level}: '
                      '${counted(best, 'fight')} won.',
            key: const ValueKey('corsair_voyage_record'),
            style: context.texts.label,
          ),
        ],
      ],
    );
  }
}

/// How hard the voyage is, with what that means.
class _Level extends StatelessWidget {
  const _Level({required this.cubit, required this.state});

  final VoyageCubit cubit;
  final VoyageChoosing state;

  @override
  Widget build(BuildContext context) => VoyageSection(
    icon: RealmIcons.sword,
    title: 'How hard is it? Level ${state.level}',
    children: [
      if (state.openLevel > 1)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var level = 1; level <= state.openLevel; level++)
              Semantics(
                identifier: 'corsair_voyage_level_$level',
                child: RealmChip(
                  key: ValueKey('corsair_voyage_level_$level'),
                  selected: level == state.level,
                  onSelected: (_) => cubit.chooseLevel(level),
                  child: Text('Level $level'),
                ),
              ),
          ],
        ),
      for (var level = 2; level <= state.level; level++)
        for (final rule in cubit.engine.rulesOf(level)) Text('• $rule'),
      if (state.openLevel < maxVoyageLevel)
        Text(
          '${state.isSurvival ? 'Beat the boss of sea 3' : 'Win a voyage'} on '
          'level ${state.openLevel}, and a harder one opens.',
          style: context.texts.small,
        ),
    ],
  );
}
