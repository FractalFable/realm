import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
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
    required this.smallCardBuilder,
    required this.onFight,
    super.key,
    this.unfinishedFight,
  });

  /// Draws a card.
  final VoyageCardBuilder cardBuilder;

  /// Draws a small card, which does nothing on a tap.
  final VoyageCardBuilder smallCardBuilder;

  /// Opens the table for a fight.
  final void Function(VoyageFight fight) onFight;

  /// The ID of the fight that the player has left in the middle, if any.
  final String? unfinishedFight;

  @override
  Widget build(BuildContext context) => CardMentionPage(
    child: BlocBuilder<VoyageCubit, VoyageState>(builder: _page),
  );

  Widget _page(BuildContext context, VoyageState state) {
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
                final size = constraints.biggest;
                final room = size.height - 2 * _margin;
                final name = '${run.sea}/${run.row}/${run.stop.runtimeType}';
                final stop = _stop(cubit, run, room);
                if (run.stop is OnMap) {
                  return _Scroll(name: name, maxWidth: .infinity, child: stop);
                }
                final layout = _StopLayout.of(run.stop, size);
                return ClipRect(
                  child: CustomMultiChildLayout(
                    delegate: layout,
                    children: [
                      LayoutId(
                        id: _Part.scene,
                        child: _scene(cubit.engine, run, size),
                      ),
                      LayoutId(
                        id: _Part.page,
                        child: _Scroll(
                          name: name,
                          maxWidth: run.stop is BeforeFight
                              ? _textWidth
                              : cardPageWidth,
                          top: layout.isBeside ? 0 : layout.sceneHeight,
                          child: stop,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    };
  }

  /// The island where the player is, beside or above what happens there.
  static Widget _scene(VoyageEngine engine, VoyageRun run, Size around) {
    final VoyageRun(:sea, :row, :column) = run;
    final place = row < 0 || column == null
        ? VoyagePlace.encounter
        : engine.mapOf(run).rows[row][column];
    return EncounterScene(
      // The same as long as the player stays.
      key: ValueKey('corsair_voyage_scene_$sea/$row'),
      run: run,
      around: around,
      place: place,
      picture: engine.pictureAt(run),
      arrives: switch (run.stop) {
        // After a fight, the ship is there already.
        AtReward() => place == .treasure,
        AfterEncounter() || VoyageOver() => false,
        _ => true,
      },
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
          smallCardBuilder: smallCardBuilder,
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

enum _Part { scene, page }

/// Keeps the ship and the island in sight: what happens lies to the right of
/// them, or below them on the water.
///
/// Only a page below them that is too tall for the window goes over them, and
/// only while the player scrolls. On a phone, it needs the whole height then.
class _StopLayout extends MultiChildLayoutDelegate {
  _StopLayout.beside(this.pageWidth) : sceneHeight = 0;

  _StopLayout.below(this.sceneHeight) : pageWidth = 0;

  /// For [stop] in a place of [size].
  factory _StopLayout.of(VoyageStop stop, Size size) {
    final Size(:width, :height) = size;
    if (width < 1000) {
      return .below(math.min(width * 0.66, height * 0.5));
    }
    final cardsWidth = (width * 0.43).clamp(480.0, 840.0);
    return switch (stop) {
      BeforeFight() => .beside(460),
      AtMarket() || VoyageOver(hasWon: true) => .beside(cardsWidth),
      AtReward(:final cards, :final treasures)
          when cards.isNotEmpty || treasures.isNotEmpty =>
        .beside(cardsWidth),
      AfterEncounter(:final cards) when cards.isNotEmpty => .beside(cardsWidth),
      _ => .below(height * 0.45),
    };
  }

  /// If the page is beside the scene.
  final double pageWidth;

  /// If the page is below the scene: how much of the scene shows at least,
  /// before the player scrolls. The page leaves this free at its top.
  final double sceneHeight;

  bool get isBeside => pageWidth > 0;

  @override
  void performLayout(Size size) {
    final Size(:width, :height) = size;
    final page = layoutChild(
      _Part.page,
      BoxConstraints(
        minWidth: isBeside ? pageWidth : width,
        maxWidth: isBeside ? pageWidth : width,
        maxHeight: height,
      ),
    );
    final left = height - page.height;
    positionChild(
      _Part.page,
      isBeside ? Offset(width - pageWidth, left / 2) : Offset(0, left),
    );
    layoutChild(
      _Part.scene,
      .tight(
        isBeside
            ? Size(width - pageWidth, height * 0.9)
            : Size(width, sceneHeight + left),
      ),
    );
    positionChild(_Part.scene, .zero);
  }

  @override
  bool shouldRelayout(_StopLayout old) =>
      old.pageWidth != pageWidth || old.sceneHeight != sceneHeight;
}

/// Starts at the top again for every stop.
class _Scroll extends StatelessWidget {
  const _Scroll({
    required this.name,
    required this.maxWidth,
    required this.child,
    this.top = 0,
  });

  final String name;

  /// How much it can use, even if the window is wider.
  final double maxWidth;

  /// Free above [child].
  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: ValueKey('corsair_voyage_$name'),
    padding: const EdgeInsets.all(_margin) + .only(top: top),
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
  Widget build(BuildContext context) => RunStatusBar(
    status: [
      Hearts(
        left: run.lives,
        all: maxVoyageLives,
        label: '${run.lives} of $maxVoyageLives lives',
      ),
      Text('Level ${run.level}', style: context.texts.label),
      if (run.isSurvival)
        IconCount(
          name: 'corsair_voyage_wins',
          icon: RealmIcons.trophy,
          text: '${run.wins} won',
          label: 'Survival run: ${counted(run.wins, 'fight')} won',
        ),
      IconCount(
        name: 'corsair_voyage_gold',
        icon: RealmIcons.coins,
        text: '${run.gold}',
        label: '${run.gold} gold',
      ),
    ],
    actions: [
      // At the end, the page itself has a button for it.
      if (run.stop is! VoyageOver) _newVoyage(context),
      NamedButton(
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
        : NamedButton(
            name: name,
            label: label,
            icon: RealmIcons.flagPennant,
            kind: RealmButton.quiet,
            onPressed: ask,
          );
  }
}
