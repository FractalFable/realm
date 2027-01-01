import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/table_zones.dart';

/// Lets the player say for each [TapChoice] whether one tap is enough.
class const TapChoiceOptions({
  required final PlayerLooks looks,
  required final CardCatalog catalog,
  super.key,
}) extends StatelessWidget {
  (String title, String about) _textOf(TapChoice choice, String tap) {
    final words = catalog.words;
    return switch (choice) {
      .counter => (words.counter, 'With a card of your hand'),
      .play => ('Play a card', 'From your hand, in your turn'),
      .attack => ('Attack', 'When you $tap the target'),
      .block => ('Block', 'When you $tap the card that blocks'),
      .makeRoom => (
        'Make room',
        'When a card has to leave your full board for a new one',
      ),
      .target => ('Choose one card', 'On the table or in your hand'),
      .search => (
        'Search your deck',
        'When you take one of the cards you look at',
      ),
      .elsewhere => (
        'Choose from the ${words.trash} or ${words.life}',
        'When one card is enough',
      ),
      .several => (
        'Choose several cards',
        'If off, the last card that you can choose confirms them all, unless '
            'their order counts',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = !TableMetrics.hasRoomyRail(MediaQuery.sizeOf(context));
    final tap = isPhone ? 'tap' : 'click';
    final rules = catalog.rules;
    return ListenableBuilder(
      listenable: looks,
      builder: (context, _) {
        final look = looks.look;
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            Text(
              'On: the first $tap chooses a card, and you confirm it. '
              'Off: the first $tap counts at once. '
              'A card or an arrow that you drag always counts at once.',
              style: context.texts.body.copyWith(color: context.colors.inkSoft),
            ),
            for (final choice in TapChoice.values)
              if (switch (choice) {
                .counter => rules.uses(.counter),
                .block => rules.uses(.block),
                .makeRoom => rules.fullBoard != .refuse,
                _ => true,
              })
                if (_textOf(choice, tap) case (final title, final about))
                  Semantics(
                    identifier: 'corsair_confirm_${choice.name}',
                    child: RealmSwitchTile(
                      key: ValueKey('corsair_confirm_${choice.name}'),
                      padding: .zero,
                      title: Text(title),
                      subtitle: Text(about),
                      value: !look.isOneTap(choice),
                      onChanged: (confirms) => looks.look = looks.look.withTap(
                        choice,
                        isOneTap: !confirms,
                      ),
                    ),
                  ),
          ],
        );
      },
    );
  }
}
