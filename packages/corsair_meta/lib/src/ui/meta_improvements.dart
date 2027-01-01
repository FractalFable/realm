import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/meta_cubit.dart';
import '../cubit/meta_state.dart';
import 'meta_labels.dart';

/// Lets decks improve themselves, and shows what they changed.
class MetaImprovements extends StatefulWidget {
  const MetaImprovements({required this.cubit, required this.state, super.key});

  final MetaCubit cubit;
  final MetaState state;

  @override
  State<MetaImprovements> createState() => _MetaImprovementsState();
}

class _MetaImprovementsState extends State<MetaImprovements> {
  static const _all = '';

  /// Id of the deck to improve, or [_all].
  String _chosen = _all;

  @override
  Widget build(BuildContext context) {
    final MetaImprovements(:cubit, :state) = widget;
    final chosen = state.decks.any((deck) => deck.id == _chosen)
        ? _chosen
        : _all;
    final job = state.job;
    return TitledCard(
      icon: RealmIcons.magicWand,
      title: 'Improve decks',
      hint:
          'A deck swaps cards for as long as that wins it more matches '
          'against the chosen decks. It keeps its '
          '${cubit.catalog.words.leader}. Your saved '
          'decks stay as they are.',
      children: [
        Semantics(
          identifier: 'corsair_meta_improve_deck',
          child: RealmSelect<String>(
            key: const ValueKey('corsair_meta_improve_deck'),
            label: 'Deck',
            value: chosen,
            options: [
              const RealmOption(
                value: _all,
                child: Text('All chosen decks, one after another'),
              ),
              for (final deck in state.decks)
                RealmOption(value: deck.id, child: Text(deck.deck.name)),
            ],
            onChanged: state.isRunning
                ? null
                : (id) => setState(() => _chosen = id),
          ),
        ),
        RealmSegments<MetaEffort>(
          segments: [
            for (final effort in MetaEffort.values)
              RealmSegment(
                value: effort,
                key: ValueKey('corsair_meta_effort_${effort.name}'),
                identifier: 'corsair_meta_effort_${effort.name}',
                child: Text(effort.label),
              ),
          ],
          selected: state.effort,
          onSelected: state.isRunning ? null : cubit.setEffort,
        ),
        if (job is MetaImproving)
          MetaProgress(
            text: job.isChecking
                ? '${job.deckName}: checking the result in new matches'
                : '${job.deckName}: trying other cards',
            job: job,
            onStop: cubit.stop,
          )
        else
          NamedButton(
            name: 'corsair_meta_improve',
            label: 'Improve',
            icon: RealmIcons.sparkle,
            onPressed: state.canRun
                ? () => chosen == _all
                      ? cubit.improveAll()
                      : cubit.improve(chosen)
                : null,
          ),
        for (final improvement in state.improvements) ...[
          const RealmDivider(),
          _Improvement(
            key: ValueKey(improvement.id),
            improvement: improvement,
            catalog: cubit.catalog,
            onSave: () => cubit.save(improvement),
          ),
        ],
        if (state.hasBetterDecks) ...[
          const RealmDivider(),
          NamedButton(
            name: 'corsair_meta_simulate_improved',
            label: 'Simulate with improved decks',
            icon: RealmIcons.play,
            onPressed: state.canRun
                ? () => cubit.simulate(improved: true)
                : null,
          ),
        ],
      ],
    );
  }
}

/// How far a run is, and a way to stop it.
class MetaProgress extends StatelessWidget {
  const MetaProgress({
    required this.text,
    required this.job,
    required this.onStop,
    super.key,
  });

  final String text;
  final MetaRunning job;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 8,
    children: [
      Text(text, style: context.texts.label),
      RealmProgressBar(value: job.progress, semanticsLabel: text),
      Text(timeLeftText(job.timeLeft), style: context.texts.small),
      NamedButton(
        name: 'corsair_meta_stop',
        label: 'Stop',
        icon: RealmIcons.close,
        onPressed: onStop,
      ),
    ],
  );
}

class _Improvement extends StatelessWidget {
  const _Improvement({
    required this.improvement,
    required this.catalog,
    required this.onSave,
    super.key,
  });

  final DeckImprovement improvement;
  final CardCatalog catalog;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final DeckImprovement(
      :before,
      :after,
      :winRateBefore,
      :winRateAfter,
      :margin,
      :saving,
      :isBetter,
    ) = improvement;
    final changes = deckDifference(before, after).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Text(before.name, style: context.texts.name),
        if (!isBetter)
          Text(
            'No better build found. It wins ${percentText(winRateBefore)} of its '
            'matches as it is.',
          )
        else ...[
          Text(
            'Wins ${percentText(winRateAfter)} of its matches instead of '
            '${percentText(winRateBefore)}. The gain can be '
            'off by up to ${(margin * 100).ceil()} points.',
          ),
          if (improvement.isAgainstWeakPlayers)
            Text(
              'Against good players this deck still loses nearly every match. '
              'So here its opponents played worse, and only the difference '
              'counts.',
              style: context.texts.small,
            ),
          for (final MapEntry(key: card, value: copies) in changes)
            CardMention(
              card: catalog.require(card),
              child: Text(
                '${copies > 0 ? '+' : '−'}${copies.abs()} '
                '${catalog.require(card).nameWithId}',
                semanticsLabel:
                    '${copies.abs()} ${copies > 0 ? 'more' : 'fewer'}: '
                    '${catalog.require(card).nameWithId}',
                style: context.texts.label.copyWith(
                  color: copies > 0
                      ? context.colors.leaf
                      : context.colors.danger,
                ),
              ),
            ),
          if (saving == .failed)
            Semantics(
              liveRegion: true,
              child: Text(
                'The deck could not be saved. Try again.',
                style: TextStyle(color: context.colors.danger),
              ),
            ),
          NamedButton(
            name: 'corsair_meta_save_${improvement.id}',
            label: switch (saving) {
              .notYet || .failed => 'Save as a new deck',
              .now => 'Saving',
              .done => 'Saved',
            },
            icon: saving == .done ? RealmIcons.check : RealmIcons.save,
            onPressed: saving == .notYet || saving == .failed ? onSave : null,
          ),
        ],
      ],
    );
  }
}
