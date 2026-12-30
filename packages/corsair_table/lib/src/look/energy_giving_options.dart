import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/energy_pool_art.dart';
import '../ui/table_zones.dart';
import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose how Energy is given, and what its pool looks like.
class const EnergyGivingOptions({
  required final PlayerLooks looks,

  /// What the operator calls Energy.
  required final String label,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // There, the table has a button that puts it back.
    final isPhone = !TableMetrics.hasRoomyRail(MediaQuery.sizeOf(context));
    final click = isPhone ? 'tap' : 'click';
    final soft = context.texts.body.copyWith(color: context.colors.inkSoft);
    return ListenableBuilder(
      listenable: looks,
      builder: (context, _) {
        final chosen = looks.look.energyGiving;
        return Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final giving in EnergyGiving.values)
                  _Choice(
                    giving: giving,
                    isChosen: giving == chosen,
                    onPressed: () =>
                        looks.look = looks.look.copyWith(energyGiving: giving),
                  ),
              ],
            ),
            Text(
              chosen.hasPool
                  ? 'Press the pool to take one $label, or hold on to take '
                        'more. "Take All"${isPhone ? '' : ' or the A key'} '
                        'takes the rest. Then $click a card. '
                        '${isPhone ? '"Put Back"' : 'A right-click, or a click next to the cards,'} puts all '
                        'of it back.'
                  : 'Press the button, $click a card, and choose how much '
                        '$label it gets. You can also drag the button onto a '
                        'card.',
              style: soft,
            ),
            // A phone has no wheel.
            if (chosen.hasPool && !isPhone)
              Semantics(
                identifier: 'corsair_scrolls_energy',
                child: RealmSwitchTile(
                  key: const ValueKey('corsair_scrolls_energy'),
                  padding: .zero,
                  title: const Text('Mouse wheel'),
                  subtitle: Text(
                    'Over the pool or one of your cards, scroll up for one more '
                    '$label, and down to put one back',
                  ),
                  value: looks.look.scrollsEnergy,
                  onChanged: (value) =>
                      looks.look = looks.look.copyWith(scrollsEnergy: value),
                ),
              ),
          ],
        );
      },
    );
  }
}

class const _Choice({
  required final EnergyGiving giving,
  required final bool isChosen,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  static const _size = Size(116, 84);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final id = 'corsair_energy_giving_${giving.name}';
    final corners = BorderRadius.circular(8);
    return Semantics(
      identifier: id,
      child: RealmPressable(
        key: ValueKey(id),
        onPressed: onPressed,
        selected: isChosen,
        corners: corners,
        child: SizedBox(
          width: _size.width,
          child: Column(
            spacing: 4,
            children: [
              Container(
                height: _size.height,
                alignment: .center,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: colors.sunken,
                  borderRadius: corners,
                  border: Border.all(
                    color: isChosen ? colors.brand : colors.lineStrong,
                    width: isChosen ? 3 : 1,
                  ),
                ),
                child: giving.hasPool
                    ? EnergyPoolArt(look: giving, count: 10, total: 10)
                    : Icon(
                        RealmIcons.lightning,
                        size: 36,
                        color: colors.inkSoft,
                      ),
              ),
              Text(
                giving.label,
                textAlign: .center,
                style: context.texts.small.copyWith(
                  color: isChosen ? colors.brand : colors.ink,
                  fontWeight: isChosen ? .w700 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
