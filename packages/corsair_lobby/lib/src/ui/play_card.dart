import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'solo_setup_dialog.dart';

/// A solo mode with a screen of its own.
@immutable
class const SoloMode({
  /// Key and identifier of its button: `corsair_mode_<name>_button`.
  required final String name,

  /// In front of [label].
  required final IconData icon,

  /// What the button says.
  required final String label,

  /// For whom this is, in a sentence.
  required final String hint,

  /// Opens the mode.
  required final VoidCallback onOpen,
});

/// How to play without other people, for which nobody has to sign in.
class SoloPlayCard extends StatelessWidget {
  /// Creates a [SoloPlayCard].
  const SoloPlayCard({
    required this.onPlaySolo,
    super.key,
    this.onSoloSetup,
    this.onPlayGoldfish,
    this.onContinueSolo,
    this.onContinueGoldfish,
    this.onReviewMatches,
    this.modes = const [],
  });

  /// More to play alone, below the single matches.
  final List<SoloMode> modes;

  /// Goes on with the unfinished match against the bot, if there is one. The
  /// other ways to play then replace it.
  final VoidCallback? onContinueSolo;

  /// Goes on with the unfinished table without an opponent, if there is one.
  final VoidCallback? onContinueGoldfish;

  /// Shows the matches that were played, if there are any.
  final VoidCallback? onReviewMatches;

  /// Starts a match against the bot at once.
  final VoidCallback onPlaySolo;

  /// Lets people choose the bot and its deck first.
  final VoidCallback? onSoloSetup;

  /// Starts a table without an opponent.
  final VoidCallback? onPlayGoldfish;

  @override
  Widget build(BuildContext context) => PlayWayCard(
    icon: RealmIcons.robot,
    title: 'Solo',
    hint: 'Against the computer, right away. No account needed.',
    children: [
      if (onContinueSolo != null)
        Semantics(
          identifier: 'corsair_continue_solo_button',
          child: RealmButton(
            key: const ValueKey('corsair_continue_solo_button'),
            onPressed: onContinueSolo,
            icon: const Icon(RealmIcons.play),
            child: const Text('Continue Match'),
          ),
        ),
      Semantics(
        identifier: 'corsair_quick_solo_button',
        child: onContinueSolo == null
            ? RealmButton(
                key: const ValueKey('corsair_quick_solo_button'),
                onPressed: onPlaySolo,
                icon: const Icon(RealmIcons.play),
                child: const Text('Quick Solo Bot'),
              )
            : RealmButton.soft(
                key: const ValueKey('corsair_quick_solo_button'),
                onPressed: onPlaySolo,
                icon: const Icon(RealmIcons.robot),
                child: const Text('New Solo Match'),
              ),
      ),
      if (onContinueSolo != null)
        Text(
          'A new match replaces the unfinished one.',
          textAlign: .center,
          style: context.texts.small,
        ),
      if (onSoloSetup != null)
        Semantics(
          identifier: 'corsair_solo_setup_button',
          child: RealmButton.outline(
            key: const ValueKey('corsair_solo_setup_button'),
            onPressed: onSoloSetup,
            icon: const Icon(RealmIcons.sliders),
            child: const Text('Solo Setup'),
          ),
        ),
      if (onReviewMatches != null)
        Semantics(
          identifier: 'corsair_review_matches_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_review_matches_button'),
            onPressed: onReviewMatches,
            icon: const Icon(RealmIcons.arrowCounterClockwise),
            child: const Text('Review a Match'),
          ),
        ),
      if (onContinueGoldfish != null)
        Semantics(
          identifier: 'corsair_continue_goldfish_button',
          child: RealmButton.outline(
            key: const ValueKey('corsair_continue_goldfish_button'),
            onPressed: onContinueGoldfish,
            icon: const Icon(RealmIcons.flask),
            child: const Text('Continue Practice'),
          ),
        ),
      if (onPlayGoldfish != null) ...[
        Semantics(
          identifier: 'corsair_quick_goldfish_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_quick_goldfish_button'),
            onPressed: onPlayGoldfish,
            icon: const Icon(RealmIcons.flask),
            child: Text(
              onContinueGoldfish == null ? 'Goldfish Practice' : 'New Practice',
            ),
          ),
        ),
        Text(
          onContinueGoldfish == null
              ? 'Goldfish: try your deck alone, without an opponent.'
              : 'A new practice replaces the unfinished one.',
          textAlign: .center,
          style: context.texts.small,
        ),
      ],
      for (final mode in modes) ...[
        const RealmDivider(space: 16),
        Semantics(
          identifier: 'corsair_mode_${mode.name}_button',
          child: RealmButton.soft(
            key: ValueKey('corsair_mode_${mode.name}_button'),
            onPressed: mode.onOpen,
            icon: Icon(mode.icon),
            child: Text(mode.label),
          ),
        ),
        Text(mode.hint, textAlign: .center, style: context.texts.small),
      ],
    ],
  );
}

/// A card with one way to play.
class PlayWayCard extends StatelessWidget {
  /// Creates a [PlayWayCard].
  const PlayWayCard({
    required this.icon,
    required this.title,
    required this.hint,
    required this.children,
    super.key,
  });

  /// In front of [title].
  final IconData icon;

  /// A word or two.
  final String title;

  /// Says for whom this is.
  final String hint;

  /// The controls, from the top to the bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        PlayWayTitle(icon: icon, title: title),
        Text(hint, style: context.texts.small),
        ...children,
      ],
    ),
  );
}

/// The heading of one way to play.
class PlayWayTitle extends StatelessWidget {
  /// Creates a [PlayWayTitle].
  const PlayWayTitle({required this.icon, required this.title, super.key});

  /// In front of [title].
  final IconData icon;

  /// A word or two.
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Icon(icon, size: 20, color: context.colors.brand),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: context.texts.name),
        ),
      ),
    ],
  );
}

/// A deck by its name, with its Leader and the colors of that.
class DeckLabel extends StatelessWidget {
  /// Creates a [DeckLabel].
  const DeckLabel({
    required this.deck,
    required this.leader,
    this.words = const GameWords(),
    super.key,
  });

  /// What the game calls its parts.
  final GameWords words;

  /// The deck.
  final SavedDeckDto deck;

  /// The Leader of [deck], if the cards are known.
  final CardDefinition? leader;

  @override
  Widget build(BuildContext context) {
    final leader = this.leader;
    final colors = [
      for (final color in CardColor.values)
        if (leader?.colors.contains(color) ?? false) color,
    ];
    return Text.rich(
      TextSpan(
        text: '${deck.name}\n',
        style: context.texts.name,
        children: [
          for (final color in colors)
            WidgetSpan(
              alignment: .middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SoloColorDot(color: color),
              ),
            ),
          TextSpan(
            text: leader == null
                ? '${words.leader} ${deck.leaderId}'
                : '${leader.nameWithId} • ${colors.map(soloColorLabel).join(' / ')}',
            style: context.texts.small,
          ),
        ],
      ),
    );
  }
}
