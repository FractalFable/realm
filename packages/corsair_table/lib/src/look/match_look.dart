import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';

import '../cubit/table_state.dart';
import 'player_look.dart';

/// What the players of an online match see of each other's looks.
extension SharedLook on PlayerLook {
  /// What the others at the table get to see: the side of [mine] and its arrow.
  MatchLook shownToOthers(PictureCrop Function(String id) cropOf) {
    MatchPicture? picture(LookDesign? design) => switch (design) {
      OwnPicture(:final id) => switch (cropOf(id)) {
        PictureCrop(:final x, :final y, :final zoom) => MatchPicture(
          id: id,
          x: x,
          y: y,
          zoom: zoom,
        ),
      },
      DrawnDesign() || SharedPicture() || null => null,
    };
    return MatchLook(
      mat: _drawn(mine.mat),
      sleeve: _drawn(mine.sleeve),
      matPicture: picture(mine.mat),
      sleevePicture: picture(mine.sleeve),
      arrow: arrow.name,
      arrowColor: arrowColor.name,
    );
  }

  static MatchDesign? _drawn(LookDesign? design) => switch (design) {
    DrawnDesign(:final pattern, :final color) => MatchDesign(
      pattern: pattern.name,
      color: color.name,
    ),
    OwnPicture() || SharedPicture() || null => null,
  };

  /// The same with [look] of another player on one side, whose own pictures come
  /// from [fileOf]. What this version does not know, and a picture that is not
  /// there, looks as the app comes.
  PlayerLook withOther(
    MatchLook look, {
    required bool isMine,
    required Uint8List? Function(String id) fileOf,
  }) {
    LookDesign? read(MatchPicture? picture, MatchDesign? design) {
      final file = picture == null || !showsOthersPictures
          ? null
          : fileOf(picture.id);
      return picture != null && file != null
          ? SharedPicture(
              file,
              PictureCrop(x: picture.x, y: picture.y, zoom: picture.zoom),
            )
          : _read(design);
    }

    return withSide(
      SideLook(
        mat: read(look.matPicture, look.mat),
        sleeve: read(look.sleevePicture, look.sleeve),
      ),
      isMine: isMine,
    ).withArrow(
      isMine: isMine,
      style: ArrowStyle.values.asNameMap()[look.arrow] ?? .map,
      color: ArrowColor.values.asNameMap()[look.arrowColor] ?? .red,
    );
  }

  static LookDesign? _read(MatchDesign? design) => switch ((
    LookPattern.values.asNameMap()[design?.pattern],
    LookColor.values.asNameMap()[design?.color],
  )) {
    (final pattern?, final color?) => DrawnDesign(pattern, color),
    _ => null,
  };
}

/// Gives each side of [table] the look of its Leader or, if people play against
/// each other, of whoever plays it. Goes around the table, and dialogs of the table take it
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
    if (table == null) return chosen;
    if (looks == null) {
      final top = table.topBoard.leader.cardId;
      final look = chosen
          .playing(table.bottomBoard.leader.cardId, isMine: true)
          .playing(top, isMine: false);
      // One playmat below both sides would cover that of the other Leader.
      return look.leaders.containsKey(PlayerLook.leaderNumber(top))
          ? look.copyWith(isOneMat: false)
          : look;
    }
    PlayerLook give(PlayerLook look, PlayerSeat seat, {required bool isMine}) =>
        seat == table.ownSeat
        ? look
              .withSideLook(chosen.sideLook(isMine: true), isMine: isMine)
              .playing(
                table.projectedState.boardOf(seat).leader.cardId,
                isMine: isMine,
              )
        : look.withOther(
            looks[seat] ?? const MatchLook(),
            isMine: isMine,
            fileOf: (id) => table.lookPictures[lookPictureKey(seat, id)],
          );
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
      old.table.lookPictures != table.lookPictures ||
      old.table.ownSeat != table.ownSeat ||
      old.table.bottomSeat != table.bottomSeat ||
      old.table.bottomBoard.leader.cardId != table.bottomBoard.leader.cardId ||
      old.table.topBoard.leader.cardId != table.topBoard.leader.cardId;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      TableLookScope(table: table, child: child);
}
