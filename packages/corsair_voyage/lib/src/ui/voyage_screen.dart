import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import '../cubit/voyage_state.dart';
import 'encounter_scene.dart';
import 'voyage_card_picker.dart';
import 'voyage_encounter_view.dart';
import 'voyage_fight_view.dart';
import 'voyage_map_view.dart';
import 'voyage_parts.dart';
import 'voyage_start_view.dart';
import 'voyage_stop_views.dart';

/// A voyage: the choice of a Leader, the map, and every stop on the way. The
/// fights themselves happen on the table of the app.
class VoyageScreen extends StatelessWidget {
  /// Creates a [VoyageScreen].
  const VoyageScreen({
    required this.cardBuilder,
    required this.onFight,
    super.key,
    this.unfinishedFight,
  });

  /// Draws a card.
  final VoyageCardBuilder cardBuilder;

  /// Opens the table for a fight.
  final void Function(VoyageFight fight) onFight;

  /// The ID of the fight that the player has left in the middle, if any.
  final String? unfinishedFight;

  @override
  Widget build(BuildContext context) => BlocBuilder<VoyageCubit, VoyageState>(
    builder: (context, state) {
      final cubit = context.read<VoyageCubit>();
      return switch (state) {
        VoyageUnavailable() => const Center(
          child: Padding(
            padding: .all(24),
            child: Text(
              'No voyage can start with these cards.',
              key: ValueKey('corsair_voyage_unavailable'),
              textAlign: .center,
            ),
          ),
        ),
        final VoyageChoosing state => _Scroll(
          name: 'start',
          maxWidth: cardPageWidth,
          child: VoyageStartView(
            cubit: cubit,
            state: state,
            cardBuilder: cardBuilder,
          ),
        ),
        VoyageUnderway(:final run, :final isSaved) => Column(
          crossAxisAlignment: .stretch,
          children: [
            _Status(cubit: cubit, run: run, cardBuilder: cardBuilder),
            if (!isSaved)
              const Padding(
                padding: .fromLTRB(16, 8, 16, 0),
                child: RealmTag(
                  key: ValueKey('corsair_voyage_not_saved'),
                  tone: .bad,
                  icon: Icon(RealmIcons.warning),
                  child: Text(
                    'This device has no room to keep your voyage. It is lost '
                    'when you close the page.',
                  ),
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final room = constraints.maxHeight - 2 * _margin;
                  final page = _Scroll(
                    name: '${run.sea}/${run.row}/${run.stop.runtimeType}',
                    maxWidth: switch (run.stop) {
                      OnMap() => .infinity,
                      AtMarket() ||
                      AtHarbor() ||
                      AtEncounter() ||
                      AfterEncounter() => cardPageWidth,
                      AtReward() => _rewardWidth,
                      _ => _textWidth,
                    },
                    child: switch (_stop(cubit, run, room)) {
                      final map when run.stop is OnMap => map,
                      final stop => _onScene(
                        run.stop,
                        room,
                        constraints.biggest,
                        stop,
                      ),
                    },
                  );
                  return run.stop is OnMap
                      ? page
                      : Stack(
                          fit: .expand,
                          children: [_scene(cubit.engine, run), page],
                        );
                },
              ),
            ),
          ],
        ),
      };
    },
  );

  /// The island where the player is, behind everything that happens there.
  static Widget _scene(VoyageEngine engine, VoyageRun run) {
    final VoyageRun(:sea, :row, :column) = run;
    return EncounterScene(
      // The same as long as the player stays.
      key: ValueKey('corsair_voyage_scene_$sea/$row'),
      run: run,
      place: row < 0 || column == null
          ? .encounter
          : engine.mapOf(run).rows[row][column],
      picture: engine.pictureAt(run),
      arrives: switch (run.stop) {
        AtReward(:final gold) => gold == 0,
        AfterEncounter() || VoyageOver() => false,
        _ => true,
      },
    );
  }

  /// Puts [child] where it leaves the island in sight if there is something to
  /// choose there, or in the middle.
  static Widget _onScene(
    VoyageStop stop,
    double room,
    Size size,
    Widget child,
  ) {
    final part = switch (stop) {
      AtEncounter() || AtHarbor() => 0.86,
      AfterEncounter() => 0.4,
      _ => 0.0,
    };
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: math.max(room, 0)),
      child: Align(
        alignment: part > 0 ? .bottomCenter : .center,
        child: Padding(
          padding: .only(
            top: math.min(
              EncounterScene.depthOf(size) * part,
              math.max(room * 0.5, 0),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _stop(VoyageCubit cubit, VoyageRun run, double room) =>
      switch (run.stop) {
        OnMap() => VoyageMapView(
          map: cubit.engine.mapOf(run),
          run: run,
          sea: cubit.engine.seaOf(run),
          islands: cubit.engine.islandsOf(run),
          pictures: cubit.engine.content.places,
          room: room,
          onSail: (column) =>
              cubit.act((run) => cubit.engine.sail(run, column)),
        ),
        BeforeFight() => VoyageFightView(
          // A kept fight is always one of this map: see VoyageEngine.repaired.
          fight: cubit.fight!,
          run: run,
          isOpen: cubit.fight!.id == unfinishedFight,
          cardBuilder: cardBuilder,
          onFight: onFight,
        ),
        final AtReward reward => VoyageRewardView(
          cubit: cubit,
          run: run,
          cardBuilder: cardBuilder,
          reward: reward,
        ),
        final AtMarket market => VoyageMarketView(
          cubit: cubit,
          run: run,
          cardBuilder: cardBuilder,
          market: market,
        ),
        AtHarbor() => VoyageHarborView(
          cubit: cubit,
          run: run,
          cardBuilder: cardBuilder,
        ),
        AtEncounter(:final id) => VoyageEncounterView(
          cubit: cubit,
          run: run,
          encounter: cubit.engine.encounter(id),
        ),
        final AfterEncounter stop => VoyageNewsView(
          cubit: cubit,
          run: run,
          cardBuilder: cardBuilder,
          stop: stop,
        ),
        VoyageOver(:final hasWon) => VoyageOverView(
          cubit: cubit,
          run: run,
          cardBuilder: cardBuilder,
          hasWon: hasWon,
        ),
      };
}

/// Around every stop.
const double _margin = 16;

/// How wide pages without cards are.
const double _textWidth = 760;

/// How wide the page with the loot is: three cards.
const double _rewardWidth = 980;

/// Starts at the top again for every stop.
class _Scroll extends StatelessWidget {
  const _Scroll({
    required this.name,
    required this.maxWidth,
    required this.child,
  });

  final String name;

  /// How much it can use, even if the window is wider.
  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: ValueKey('corsair_voyage_$name'),
    padding: const .all(_margin),
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: RealmSelectionArea(child: child),
      ),
    ),
  );
}

/// The lives, the gold, and the ways to the deck and to a new voyage, above
/// every stop.
class _Status extends StatelessWidget {
  const _Status({
    required this.cubit,
    required this.run,
    required this.cardBuilder,
  });

  final VoyageCubit cubit;
  final VoyageRun run;
  final VoyageCardBuilder cardBuilder;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.line)),
    ),
    child: Padding(
      padding: const .fromLTRB(16, 4, 8, 4),
      child: Wrap(
        alignment: .spaceBetween,
        crossAxisAlignment: .center,
        spacing: 12,
        children: [
          Row(
            mainAxisSize: .min,
            spacing: 16,
            children: [
              Semantics(
                container: true,
                label: '${run.lives} of $maxVoyageLives lives',
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    for (var life = 1; life <= maxVoyageLives; life++)
                      Icon(
                        life <= run.lives
                            ? RealmIcons.heart
                            : RealmIcons.heartBreak,
                        size: 22,
                        color: life <= run.lives
                            ? context.colors.danger
                            : context.colors.lineStrong,
                      ),
                  ],
                ),
              ),
              Text('Level ${run.level}', style: context.texts.label),
              Semantics(
                container: true,
                label: '${run.gold} gold',
                excludeSemantics: true,
                child: Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    Icon(
                      RealmIcons.coins,
                      size: 22,
                      color: context.colors.ember,
                    ),
                    Text(
                      '${run.gold}',
                      key: const ValueKey('corsair_voyage_gold'),
                      style: context.texts.label,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: .min,
            children: [
              // At the end, the page itself has a button for it.
              if (run.stop is! VoyageOver) _newVoyage(context),
              VoyageButton(
                name: 'corsair_voyage_deck',
                label: 'Deck (${run.deckSize})',
                icon: RealmIcons.cards,
                kind: RealmButton.quiet,
                onPressed: () => unawaited(
                  showVoyageDeck(
                    context,
                    engine: cubit.engine,
                    run: run,
                    cardBuilder: cardBuilder,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _newVoyage(BuildContext context) {
    const name = 'corsair_voyage_new';
    const label = 'New Voyage';
    void ask() => askForNewVoyage(context, cubit).ignore();
    // On a phone there is only room for the icon.
    return MediaQuery.sizeOf(context).width < 520
        ? Semantics(
            identifier: name,
            child: RealmIconButton(
              key: const ValueKey(name),
              tooltip: label,
              icon: const Icon(RealmIcons.flagPennant),
              onPressed: ask,
            ),
          )
        : VoyageButton(
            name: name,
            label: label,
            icon: RealmIcons.flagPennant,
            kind: RealmButton.quiet,
            onPressed: ask,
          );
  }
}
