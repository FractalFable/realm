import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import 'encounter_scene.dart';
import 'voyage_texts.dart';

/// Something that happens on the way, with a choice.
class VoyageEncounterView extends StatelessWidget {
  /// Creates a [VoyageEncounterView].
  const VoyageEncounterView({
    required this.cubit,
    required this.run,
    required this.encounter,
    super.key,
  });

  /// Takes the choice of the player.
  final VoyageCubit cubit;

  /// The voyage so far.
  final VoyageRun run;

  /// What happens.
  final VoyageEncounter encounter;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 20,
    children: [
      EncounterStory(
        run: run,
        picture: cubit.engine.pictureAt(run),
        title: encounter.title,
        children: [Text(encounter.text)],
      ),
      _Choices(
        children: [
          for (final (index, choice) in encounter.choices.indexed)
            _Choice(
              name: 'corsair_voyage_choice_$index',
              choice: choice,
              onPressed: cubit.engine.canChoose(run, choice)
                  ? () => cubit.act((run) => cubit.engine.choose(run, index))
                  : null,
            ),
        ],
      ),
    ],
  );
}

/// The picture of an encounter, and below it, on a sheet that lies over its
/// edge, what happens.
class EncounterStory extends StatelessWidget {
  /// Creates an [EncounterStory].
  const EncounterStory({
    required this.run,
    required this.title,
    required this.children,
    super.key,
    this.picture,
    this.arrives = true,
  });

  /// Where the player is.
  final VoyageRun run;

  /// How the island looks, if somebody has drawn it.
  final PlacePicture? picture;

  /// A few words.
  final String title;

  /// Below the [title].
  final List<Widget> children;

  /// Whether the ship is only just coming. If not, the picture is lower.
  final bool arrives;

  /// How much of the picture is below the sheet.
  static const double _overlap = 32;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // The choices stay in sight, also on a phone, however it is held. Later,
      // the new cards need the room.
      final height = math
          .min(
            MediaQuery.sizeOf(context).height * (arrives ? 0.48 : 0.26),
            constraints.maxWidth * (arrives ? 0.62 : 0.48),
          )
          .clamp(150.0, 520.0);
      return Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: EncounterScene(
              run: run,
              picture: picture,
              height: height,
              arrives: arrives,
            ),
          ),
          Padding(
            padding: .only(top: height - _overlap),
            child: Center(child: _sheet(context)),
          ),
        ],
      );
    },
  );

  Widget _sheet(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 820),
    child: Padding(
      padding: const .symmetric(horizontal: 12),
      child: RealmCard(
        padding: const .symmetric(horizontal: 20, vertical: 16),
        child: Column(
          spacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: context.texts.title,
                textAlign: .center,
              ),
            ),
            DefaultTextStyle.merge(
              textAlign: .center,
              child: Column(spacing: 6, children: children),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Side by side and equally tall where there is room, or below each other.
class _Choices extends StatelessWidget {
  const _Choices({required this.children});

  final List<Widget> children;

  static const double _gap = 16;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = (constraints.maxWidth + _gap) / children.length - _gap;
      if (width < 280 * MediaQuery.textScalerOf(context).scale(16) / 16) {
        return Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: children,
        );
      }
      return Center(
        child: SizedBox(
          width: math.min(
            constraints.maxWidth,
            children.length * (460 + _gap) - _gap,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: .stretch,
              spacing: _gap,
              children: [for (final child in children) Expanded(child: child)],
            ),
          ),
        ),
      );
    },
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.name,
    required this.choice,
    required this.onPressed,
  });

  final String name;
  final EncounterChoice choice;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isOpen = onPressed != null;
    final otherwise = choice.otherwise;
    return Semantics(
      identifier: name,
      child: RealmPressable.builder(
        key: ValueKey(name),
        onPressed: onPressed,
        builder: (context, states) {
          final isLit =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              color: isOpen ? colors.surface : colors.ground,
              borderRadius: Leaf.card,
              border: Border.all(
                color: isLit ? colors.brand : colors.line,
                width: 2,
              ),
            ),
            child: PressTint(
              states: states,
              corners: Leaf.card,
              child: Padding(
                padding: const .all(16),
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Text(
                            choice.label,
                            style: context.texts.name.copyWith(
                              color: isOpen ? null : colors.inkSoft,
                            ),
                          ),
                        ),
                        Icon(
                          isOpen ? RealmIcons.chevronRight : RealmIcons.lock,
                          size: 20,
                          color: isLit ? colors.brand : colors.inkSoft,
                        ),
                      ],
                    ),
                    if (otherwise == null)
                      _Outcome(choice)
                    else ...[
                      _Luck(chance: choice.chance),
                      _Outcome(choice, odds: '${choice.chance}% chance'),
                      _Outcome(otherwise, odds: 'Otherwise'),
                    ],
                    if (!isOpen)
                      Text('Not possible now.', style: context.texts.small),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// How likely it is that all goes well.
class _Luck extends StatelessWidget {
  const _Luck({required this.chance});

  /// In percent.
  final int chance;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: SizedBox(
      height: 8,
      child: Row(
        spacing: 2,
        children: [
          Expanded(
            flex: chance,
            child: ColoredBox(
              color: context.colors.leaf,
              child: const SizedBox.expand(),
            ),
          ),
          Expanded(
            flex: 100 - chance,
            child: ColoredBox(
              color: context.colors.danger,
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    ),
  );
}

/// What a choice costs and brings.
class _Outcome extends StatelessWidget {
  const _Outcome(this.choice, {this.odds});

  final EncounterChoice choice;

  /// In front, if luck decides.
  final String? odds;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    crossAxisAlignment: .center,
    children: [
      if (odds case final odds?)
        Padding(
          padding: const .only(right: 2),
          child: Text(odds, style: context.texts.small),
        ),
      for (final part in outcomeParts(choice)) OutcomeChip(part),
    ],
  );
}

/// One thing that a choice costs or brings.
class OutcomeChip extends StatelessWidget {
  /// Creates an [OutcomeChip].
  const OutcomeChip(this.part, {super.key});

  /// What to say.
  final OutcomePart part;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (background, foreground) = switch (part.kind) {
      .loss => (colors.dangerSoft, colors.onDangerSoft),
      .gold => (colors.emberSoft, colors.onEmberSoft),
      .gain => (colors.leafSoft, colors.onLeafSoft),
      .nothing => (colors.sunken, colors.ink),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: background, borderRadius: Leaf.small),
      child: Padding(
        padding: const .symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: .min,
          spacing: 6,
          children: [
            Icon(part.icon, size: 18, color: foreground),
            Flexible(
              child: Text(
                part.text,
                style: context.texts.small.copyWith(
                  color: foreground,
                  fontWeight: .w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
