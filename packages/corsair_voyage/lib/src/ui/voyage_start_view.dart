import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import '../cubit/voyage_state.dart';
import 'voyage_parts.dart';
import 'voyage_texts.dart';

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
      const Text(
        'Cross three seas with a small, weak deck and make it a great one. '
        'Every fight brings gold and new cards. Markets, harbors, and '
        'treasures make your cards stronger than they were ever printed. '
        'Your opponents grow, too. Lose three fights, and the voyage is over.',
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
      VoyageSection(
        icon: RealmIcons.compass,
        title: 'Who leads your crew?',
        children: [
          VoyageGrid(
            children: [
              for (final (index, leader) in state.leaders.indexed)
                VoyageCard(
                  picture: cardBuilder(leader),
                  captions: [colorsText(leader)],
                  button: VoyageButton(
                    name: 'corsair_voyage_start_$index',
                    label: 'Set Sail',
                    kind: RealmButton.new,
                    onPressed: () => cubit.start(leader.id),
                  ),
                ),
            ],
          ),
        ],
      ),
    ],
  );
}
