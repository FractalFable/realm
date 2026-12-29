import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import 'voyage_parts.dart';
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
    spacing: 16,
    children: [
      VoyageSheet(title: encounter.title, children: [Text(encounter.text)]),
      VoyageChoices(
        children: [
          for (final (index, choice) in encounter.choices.indexed)
            _choice(index, choice),
        ],
      ),
    ],
  );

  Widget _choice(int index, EncounterChoice choice) {
    final (:icon, :tone) = mainOutcome(choice);
    return VoyageChoice(
      name: 'corsair_voyage_choice_$index',
      icon: icon,
      tone: tone,
      label: choice.label,
      onPressed: cubit.engine.canChoose(run, choice)
          ? () => cubit.act((run) => cubit.engine.choose(run, index))
          : null,
      children: [
        if (choice.otherwise case final otherwise?) ...[
          _Luck(chance: choice.chance),
          _Outcome(choice, odds: '${choice.chance}% chance'),
          _Outcome(otherwise, odds: 'Otherwise'),
        ] else
          _Outcome(choice),
      ],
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
        Padding(padding: const .only(right: 2), child: Text(odds)),
      for (final part in outcomeParts(choice)) OutcomeChip(part),
    ],
  );
}
