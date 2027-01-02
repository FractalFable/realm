import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../game_table_screen.dart';
import '../table_zones.dart';
import 'match_questions.dart';
import 'table_status.dart';

/// Two powers, large, with a sword at the one that attacks and a shield at the
/// other.
class const BattlePowers({
  required final BattleSides sides,
  required final String label,
  required final TextStyle style,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget sign({required bool isAttacking}) => Icon(
      isAttacking ? RealmIcons.sword : RealmIcons.shield,
      size: style.fontSize,
      color: style.color,
    );
    TableRow line(int power, {required bool isAttacking}) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: sign(isAttacking: isAttacking),
        ),
        Text('$power', textAlign: .end, style: style),
      ],
    );
    return Semantics(
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: FittedBox(
        fit: .scaleDown,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: .middle,
          children: [
            line(sides.top, isAttacking: sides.isTopAttacking),
            line(sides.bottom, isAttacking: !sides.isTopAttacking),
          ],
        ),
      ),
    );
  }
}

/// Skips the steps of the bot.
Widget skipButton(BuildContext context) => NamedButton(
  name: 'corsair_skip_opponent',
  kind: RealmButton.soft,
  onPressed: context.read<TableCubit>().skipOpponentSteps,
  label: 'Skip',
);

/// Gives Energy to a card: pressed before the card, or dragged onto it. `null`
/// in a game without that.
Widget? giveButton(
  BuildContext context,
  TableActive active,
  CardCatalog catalog, {

  /// Whether it is on the mat, where the number above it says what is given.
  bool isInk = false,
}) {
  if (!catalog.rules.uses(.attach)) return null;
  final cubit = context.read<TableCubit>();
  final canAttach =
      active.allows(.attach, catalog) && active.bottomBoard.activeEnergy > 0;
  final onGive = canAttach ? cubit.toggleAttachEnergyMode : null;
  final give = isInk
      ? InkButton(
          key: const ValueKey('corsair_attach_energy'),
          onPressed: onGive,
          child: Text('Give', semanticsLabel: 'Give ${catalog.words.energy}'),
        )
      : RealmButton.outline(
          key: const ValueKey('corsair_attach_energy'),
          onPressed: onGive,
          child: Text('Give ${catalog.words.energy}'),
        );
  return Semantics(
    identifier: 'corsair_attach_energy',
    child: active.attachingEnergy
        ? isInk
              ? InkButton(
                  key: const ValueKey('corsair_attach_energy'),
                  kind: .other,
                  onPressed: cubit.toggleAttachEnergyMode,
                  child: const Text('Cancel'),
                )
              : RealmButton.soft(
                  key: const ValueKey('corsair_attach_energy'),
                  onPressed: cubit.toggleAttachEnergyMode,
                  child: const FittedBox(
                    fit: .scaleDown,
                    child: Text('Cancel'),
                  ),
                )
        : canAttach
        ? Draggable<EnergyTokenDrag>(
            data: const EnergyTokenDrag(),
            // What it fills is told by where the pointer itself is.
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: const FractionalTranslation(
              translation: Offset(-0.5, -0.5),
              child: EnergyToken(active: true, size: 40),
            ),
            child: give,
          )
        : give,
  );
}

/// Ends the turn, and is off while that is not possible.
Widget endTurnButton(
  BuildContext context,
  TableActive active,
  CardCatalog catalog,
) => NamedButton(
  name: 'corsair_end_turn',
  kind: RealmButton.new,
  onPressed: active.isViewerMainPhase
      ? () => unawaited(context.read<TableCubit>().endTurn())
      : null,
  label: endLabelOf(active, catalog),
);

/// The buttons that are there all the time: giving Energy to a card, or
/// skipping the steps of the bot, and the end of the turn.
class const TurnButtons({
  required final TableActive active,
  required final CardCatalog catalog,

  /// Below each other, as wide as the column.
  final bool stacked = false,

  /// Where the player takes Energy from, instead of the button that gives it.
  final Widget? pool,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final attach = active.opponentActing
        ? skipButton(context)
        : giveButton(context, active, catalog);
    // Always as high, so that nothing moves while the bot plays.
    final first = pool == null
        ? attach
        : SizedBox(
            height: stacked ? energyPoolSize.height + 4 : null,
            child: Center(
              widthFactor: 1,
              child: active.opponentActing ? attach : pool,
            ),
          );
    final endTurn = endTurnButton(context, active, catalog);
    return stacked
        ? Column(
            crossAxisAlignment: .stretch,
            spacing: 6,
            children: [?first, endTurn],
          )
        : FittedBox(
            fit: .scaleDown,
            child: Row(spacing: 6, children: [?first, endTurn]),
          );
  }
}
