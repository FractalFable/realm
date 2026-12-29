import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';

import '../cubit/table_state.dart';
import 'player_look.dart';

/// What the players of an online match see of each other's looks.
extension SharedLook on PlayerLook {
  /// What the others at the table get to see: the side of [mine] and its arrow.
  /// Own pictures stay on the device.
  MatchLook get shownToOthers => MatchLook(
    mat: _shared(mine.mat),
    sleeve: _shared(mine.sleeve),
    arrow: arrow.name,
    arrowColor: arrowColor.name,
  );

  static MatchDesign? _shared(LookDesign? design) => switch (design) {
    DrawnDesign(:final pattern, :final color) => MatchDesign(
      pattern: pattern.name,
      color: color.name,
    ),
    OwnPicture() || null => null,
  };

  /// The same with [look] of another player on one side. What this version does
  /// not know looks as the app comes.
  PlayerLook withOther(MatchLook look, {required bool isMine}) =>
      withSide(
        SideLook(mat: _read(look.mat), sleeve: _read(look.sleeve)),
        isMine: isMine,
      ).withArrow(
        isMine: isMine,
        style: ArrowStyle.values.asNameMap()[look.arrow] ?? .map,
        color: ArrowColor.values.asNameMap()[look.arrowColor] ?? .red,
      );

  static LookDesign? _read(MatchDesign? design) => switch ((
    LookPattern.values.asNameMap()[design?.pattern],
    LookColor.values.asNameMap()[design?.color],
  )) {
    (final pattern?, final color?) => DrawnDesign(pattern, color),
    _ => null,
  };
}

/// Gives each side of [table] the look of whoever plays it, if people play
/// against each other. Goes around the table, and dialogs of the table take it
/// with them. The settings do not, because they show what the player chose.
class const TableLookScope({
  required final TableActive table,
  required super.child,
  super.key,
}) extends InheritedTheme {
  /// What of [chosen] shows at the table around [context].
  static PlayerLook lookAt(BuildContext context, PlayerLook chosen) {
    final table = context
        .dependOnInheritedWidgetOfExactType<TableLookScope>()
        ?.table;
    final looks = table?.looks;
    if (table == null || looks == null) return chosen;
    PlayerLook give(PlayerLook look, PlayerSeat seat, {required bool isMine}) =>
        seat == table.ownSeat
        ? look
              .withSide(chosen.mine, isMine: isMine)
              .withArrow(
                isMine: isMine,
                style: chosen.arrow,
                color: chosen.arrowColor,
              )
        : look.withOther(looks[seat] ?? const MatchLook(), isMine: isMine);
    final bottom = give(chosen, table.bottomSeat, isMine: true);
    return give(
      bottom,
      table.topSeat,
      isMine: false,
    ).copyWith(isOneMat: false); // It would cover that of the other player.
  }

  @override
  bool updateShouldNotify(TableLookScope old) =>
      old.table.looks != table.looks ||
      old.table.ownSeat != table.ownSeat ||
      old.table.bottomSeat != table.bottomSeat;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      TableLookScope(table: table, child: child);
}
