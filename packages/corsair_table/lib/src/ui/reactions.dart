import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_state.dart';

({String text, IconData icon}) _look(MatchEmote emote) => switch (emote) {
  .hello => (text: 'Hello!', icon: RealmIcons.handWaving),
  .goodLuck => (text: 'Good luck!', icon: RealmIcons.clover),
  .nicePlay => (text: 'Nice play!', icon: RealmIcons.thumbsUp),
  .wellPlayed => (text: 'Well played!', icon: RealmIcons.star),
  .thanks => (text: 'Thanks!', icon: RealmIcons.heart),
  .wow => (text: 'Wow!', icon: RealmIcons.sparkle),
  .thinking => (text: 'Thinking…', icon: RealmIcons.hourglassMedium),
  .oops => (text: 'Oops!', icon: RealmIcons.warningCircle),
  .gg => (text: 'Good game!', icon: RealmIcons.handshake),
};

/// The button in the top bar with all reactions. Without [onSelected], the
/// player has to wait.
class ReactionButton extends StatelessWidget {
  /// Creates the button.
  const ReactionButton({required this.onSelected, super.key});

  /// Gets the reaction to send.
  final ValueChanged<MatchEmote>? onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_emote_picker_button',
    child: RealmMenuButton<MatchEmote>(
      key: const ValueKey('corsair_emote_picker_button'),
      tooltip: 'Send a reaction',
      icon: const Icon(RealmIcons.smiley),
      onSelected: onSelected,
      options: [
        for (final emote in MatchEmote.values)
          RealmOption(
            key: ValueKey('corsair_emote_option_${emote.name}'),
            identifier: 'corsair_emote_option_${emote.name}',
            value: emote,
            icon: Icon(_look(emote).icon),
            child: Text(_look(emote).text),
          ),
      ],
    ),
  );
}

/// The half of the table of [seat], with their [reaction] in a speech bubble at
/// the edge where they sit.
class ReactionBubbleArea extends StatelessWidget {
  /// Puts the bubble over [child].
  const ReactionBubbleArea({
    required this.seat,
    required this.handle,
    required this.reaction,
    required this.isBottom,
    required this.child,
    super.key,
  });

  /// Whose half this is.
  final PlayerSeat seat;

  /// The name of the player, for screen readers.
  final String handle;

  /// What the player has just sent.
  final ActiveEmote? reaction;

  /// Whether the player sits at the bottom of the screen.
  final bool isBottom;

  /// The board.
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: .none,
    children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: Padding(
            padding: const .all(6),
            child: Align(
              alignment: isBottom ? .bottomCenter : .topCenter,
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (bubble, animation) => ScaleTransition(
                  scale: animation,
                  alignment: isBottom ? .bottomCenter : .topCenter,
                  child: bubble,
                ),
                // A new reaction takes the place of the last one at once.
                layoutBuilder: (current, previous) =>
                    current ?? previous.lastOrNull ?? const SizedBox.shrink(),
                child: switch (reaction) {
                  null => null,
                  (:final emote, :final sentAtMs) => _Bubble(
                    key: ValueKey((emote, sentAtMs)),
                    seat: seat,
                    handle: handle,
                    emote: emote,
                  ),
                },
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.seat,
    required this.handle,
    required this.emote,
    super.key,
  });

  final PlayerSeat seat;
  final String handle;
  final MatchEmote emote;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (:text, :icon) = _look(emote);
    return Semantics(
      liveRegion: true,
      label: '$handle: $text',
      excludeSemantics: true,
      child: DecoratedBox(
        key: ValueKey('corsair_emote_pill_${seat.name}'),
        decoration: BoxDecoration(
          color: colors.night,
          borderRadius: Leaf.card,
          border: Border.all(color: colors.onNight, width: 2),
        ),
        child: Padding(
          padding: const .symmetric(horizontal: 18, vertical: 10),
          child: Row(
            mainAxisSize: .min,
            spacing: 10,
            children: [
              Icon(icon, color: colors.onNight, size: 26),
              Flexible(
                child: Text(
                  text,
                  style: context.texts.title.copyWith(color: colors.onNight),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
