import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import 'voyage_parts.dart';
import 'voyage_texts.dart';

/// The cards of the deck of [run], the cheapest first.
List<String> deckOrder(VoyageEngine engine, VoyageRun run) =>
    [...run.deck.keys]..sort((a, b) {
      final (first, second) = (engine.cardIn(run, a), engine.cardIn(run, b));
      final byCost = (first.cost ?? 0).compareTo(second.cost ?? 0);
      return byCost != 0 ? byCost : first.name.compareTo(second.name);
    });

/// Lets the player choose a card of the deck and how it gets better.
Future<void> chooseUpgrade(
  BuildContext context,
  VoyageCubit cubit,
  VoyageRun run,
  VoyageCardBuilder cardBuilder,
) => showRealmPage<void>(
  context: context,
  canDismiss: true,
  builder: (_) =>
      _UpgradePage(cubit: cubit, run: run, cardBuilder: cardBuilder),
);

/// Lets the player choose a card that leaves the deck, with all its copies.
Future<void> chooseRemoval(
  BuildContext context,
  VoyageCubit cubit,
  VoyageRun run,
  VoyageCardBuilder cardBuilder,
) => showRealmPage<void>(
  context: context,
  canDismiss: true,
  builder: (_) =>
      _RemovalPage(cubit: cubit, run: run, cardBuilder: cardBuilder),
);

class _UpgradePage extends StatefulWidget {
  const _UpgradePage({
    required this.cubit,
    required this.run,
    required this.cardBuilder,
  });

  final VoyageCubit cubit;
  final VoyageRun run;
  final VoyageCardBuilder cardBuilder;

  @override
  State<_UpgradePage> createState() => _UpgradePageState();
}

class _UpgradePageState extends State<_UpgradePage> {
  String? _chosen;

  @override
  Widget build(BuildContext context) {
    final _UpgradePage(:cubit, :run, :cardBuilder) = widget;
    final engine = cubit.engine;
    if (_chosen case final chosen?) {
      return VoyagePage(
        title: 'How should it get better?',
        backName: 'corsair_voyage_picker_back',
        onBack: () => setState(() => _chosen = null),
        children: [
          Text(
            'This counts for ${switch (run.deck[chosen]!) {
              1 => 'your copy',
              final count => 'all $count copies',
            }}, and for those that you find later.',
          ),
          VoyageGrid(
            children: [
              for (final upgrade in engine.upgradesFor(run, chosen))
                VoyageCard(
                  picture: cardBuilder(
                    engine.cardIn(
                      run.copyWith(
                        upgrades: {
                          ...run.upgrades,
                          chosen: [...?run.upgrades[chosen], upgrade.id],
                        },
                      ),
                      chosen,
                    ),
                  ),
                  cardText: upgrade.text,
                  words: engine.base.words,
                  button: VoyageButton(
                    name: 'corsair_voyage_upgrade_${upgrade.id}',
                    label: upgrade.name,
                    kind: RealmButton.new,
                    onPressed: () {
                      cubit.act(
                        (run) => engine.upgradeCard(run, chosen, upgrade.id),
                      );
                      Navigator.pop(context);
                    },
                  ),
                ),
            ],
          ),
        ],
      );
    }
    return VoyagePage(
      title: 'Upgrade a card',
      backName: 'corsair_voyage_picker_back',
      children: [
        const Text('Each card can get better $maxUpgradesPerCard times.'),
        VoyageGrid(
          children: [
            for (final id in deckOrder(engine, run))
              if (engine.upgradesFor(run, id).isNotEmpty)
                VoyageCard(
                  picture: cardBuilder(engine.cardIn(run, id)),
                  captions: [_countText(run, id)],
                  cardText: upgradesText(engine.cardIn(run, id)),
                  words: engine.base.words,
                  button: VoyageButton(
                    name: 'corsair_voyage_pick_$id',
                    label: 'Upgrade',
                    kind: RealmButton.soft,
                    onPressed: () => setState(() => _chosen = id),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

String _countText(VoyageRun run, String id) {
  final upgrades = run.upgrades[id]?.length ?? 0;
  return [
    counted(run.deck[id]!, 'copy', 'copies'),
    if (upgrades > 0) counted(upgrades, 'upgrade'),
  ].join(', ');
}

class _RemovalPage extends StatelessWidget {
  const _RemovalPage({
    required this.cubit,
    required this.run,
    required this.cardBuilder,
  });

  final VoyageCubit cubit;
  final VoyageRun run;
  final VoyageCardBuilder cardBuilder;

  Future<void> _ask(BuildContext context, String id) async {
    final engine = cubit.engine;
    final navigator = Navigator.of(context);
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        title: Text('Remove ${engine.cardIn(run, id).nameWithId}?'),
        content: Text(
          '${counted(run.deck[id]!, 'copy leaves', 'copies leave')} your deck '
          'for good${switch (run.upgrades[id]?.length ?? 0) {
            0 => '',
            1 => ', with the upgrade',
            _ => ', with the upgrades',
          }}.',
        ),
        actions: [
          VoyageButton(
            name: 'corsair_voyage_keep_card',
            label: 'Keep It',
            kind: RealmButton.quiet,
            onPressed: () => Navigator.pop(context, false),
          ),
          VoyageButton(
            name: 'corsair_voyage_confirm_removal',
            label: 'Remove',
            kind: RealmButton.danger,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      cubit.act((run) => engine.removeCard(run, id));
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = cubit.engine;
    final removable = [
      for (final id in deckOrder(engine, run))
        if (engine.canRemove(run, id)) id,
    ];
    return VoyagePage(
      title: 'Remove a card',
      backName: 'corsair_voyage_picker_back',
      children: [
        Text(
          removable.isEmpty
              ? 'Your deck needs at least $minVoyageDeckSize cards, so nothing '
                    'can leave it now.'
              : 'A smaller deck finds its best cards more often. All copies of '
                    'the card leave, and at least $minVoyageDeckSize cards have '
                    'to stay.',
        ),
        VoyageGrid(
          children: [
            for (final id in removable)
              VoyageCard(
                picture: cardBuilder(engine.cardIn(run, id)),
                captions: [_countText(run, id)],
                cardText: upgradesText(engine.cardIn(run, id)),
                words: engine.base.words,
                button: VoyageButton(
                  name: 'corsair_voyage_pick_$id',
                  label: 'Remove',
                  kind: RealmButton.soft,
                  onPressed: () => _ask(context, id).ignore(),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Lets the player set out with any of [leaders].
Future<void> chooseLeader(
  BuildContext context,
  VoyageCubit cubit,
  List<CardDefinition> leaders,
  VoyageCardBuilder cardBuilder,
) => showRealmPage<void>(
  context: context,
  canDismiss: true,
  builder: (_) =>
      _LeaderPage(cubit: cubit, leaders: leaders, cardBuilder: cardBuilder),
);

class _LeaderPage extends StatefulWidget {
  const _LeaderPage({
    required this.cubit,
    required this.leaders,
    required this.cardBuilder,
  });

  final VoyageCubit cubit;
  final List<CardDefinition> leaders;
  final VoyageCardBuilder cardBuilder;

  @override
  State<_LeaderPage> createState() => _LeaderPageState();
}

class _LeaderPageState extends State<_LeaderPage> {
  /// One color at a time, because there can be more than a hundred Leaders.
  late CardColor _color = _colors.first;

  late final List<CardColor> _colors = [
    for (final color in CardColor.values)
      if (widget.leaders.any((leader) => leader.colors.contains(color))) color,
  ];

  @override
  Widget build(BuildContext context) => VoyagePage(
    title: 'Who leads your crew?',
    backName: 'corsair_voyage_picker_back',
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final color in _colors)
            Semantics(
              identifier: 'corsair_voyage_color_${color.name}',
              child: RealmChip(
                key: ValueKey('corsair_voyage_color_${color.name}'),
                selected: color == _color,
                onSelected: (_) => setState(() => _color = color),
                child: Text(colorText(color)),
              ),
            ),
        ],
      ),
      VoyageGrid(
        children: [
          for (final leader in widget.leaders)
            if (leader.colors.contains(_color))
              VoyageCard(
                key: ValueKey(leader.id),
                picture: widget.cardBuilder(leader),
                captions: [colorsText(leader)],
                button: VoyageButton(
                  name: 'corsair_voyage_pick_${leader.id}',
                  label: 'Set Sail',
                  kind: RealmButton.new,
                  onPressed: () {
                    widget.cubit.start(leader.id);
                    Navigator.pop(context);
                  },
                ),
              ),
        ],
      ),
    ],
  );
}

/// Shows the whole deck and the treasures.
Future<void> showVoyageDeck(
  BuildContext context, {
  required VoyageEngine engine,
  required VoyageRun run,
  required VoyageCardBuilder cardBuilder,
}) => showRealmPage<void>(
  context: context,
  canDismiss: true,
  builder: (context) => VoyagePage(
    title: 'Your deck: ${run.deckSize} cards',
    backName: 'corsair_voyage_deck_back',
    children: [
      if (run.treasures.isNotEmpty)
        VoyageSection(
          icon: RealmIcons.package,
          title: 'Treasures',
          children: [
            for (final id in run.treasures)
              TreasureTile(treasure: engine.treasure(id)),
          ],
        ),
      VoyageGrid(
        children: [
          VoyageCard(
            picture: cardBuilder(engine.leaderIn(run)),
            captions: ['Your ${engine.base.words.leader}'],
            cardText: upgradesText(engine.leaderIn(run)),
            words: engine.base.words,
          ),
          for (final id in deckOrder(engine, run))
            VoyageCard(
              picture: cardBuilder(engine.cardIn(run, id)),
              captions: [_countText(run, id)],
              cardText: upgradesText(engine.cardIn(run, id)),
              words: engine.base.words,
            ),
        ],
      ),
    ],
  ),
);

/// Gives up the voyage of [cubit] for a new one, if the player is sure.
Future<void> askForNewVoyage(BuildContext context, VoyageCubit cubit) async {
  final isSure = await showRealmDialog<bool>(
    context: context,
    builder: (context) => RealmDialog(
      title: const Text('Start a new voyage?'),
      content: const Text(
        'This one ends here. You lose its deck and everything in it.',
      ),
      actions: [
        VoyageButton(
          name: 'corsair_voyage_keep_going',
          label: 'Keep Going',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.pop(context, false),
        ),
        VoyageButton(
          name: 'corsair_voyage_confirm_new',
          label: 'New Voyage',
          kind: RealmButton.danger,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  if (isSure ?? false) {
    cubit
      ..act(cubit.engine.giveUp)
      ..startAgain();
  }
}

/// A page on top of the voyage, whose [children] scroll.
class VoyagePage extends StatelessWidget {
  /// Creates a [VoyagePage].
  const VoyagePage({
    required this.title,
    required this.backName,
    required this.children,
    super.key,
    this.onBack,
  });

  /// In the bar at the top.
  final String title;

  /// Key and identifier of the button to go back.
  final String backName;

  /// What that button does instead of closing the page.
  final VoidCallback? onBack;

  /// From the top to the bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      RealmTopBar(
        title: Text(title),
        leading: Semantics(
          identifier: backName,
          child: RealmBackButton(key: ValueKey(backName), onPressed: onBack),
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          key: ValueKey(title),
          padding: const .all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: cardPageWidth),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: children,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
