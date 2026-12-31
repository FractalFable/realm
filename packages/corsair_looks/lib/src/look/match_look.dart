import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';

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
      style: .named(look.arrow),
      color: .named(look.arrowColor, style: .named(look.arrow)),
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

/// The name of the picture [id] of the player in [seat].
String lookPictureKey(PlayerSeat seat, String id) => '${seat.name}/$id';

/// Gives each side of a table the look of its Leader or, if people play against
/// each other, of whoever plays it. Goes around the table, and dialogs of the table take it
/// with them. The settings do not, because they show what the player chose.
class const TableLookScope({
  /// The player at the bottom.
  required final PlayerSeat bottomSeat,

  /// The printed cards of the Leaders.
  required final String bottomLeader,
  required final String topLeader,

  /// The seat of whoever uses the app, or `null` if they only watch.
  required final PlayerSeat? ownSeat,

  /// What people who play against each other see of their looks, or `null` if they
  /// do not.
  required final Map<PlayerSeat, MatchLook>? looks,

  /// The pictures in [looks] that have come so far, by [lookPictureKey].
  required final Map<String, Uint8List> pictures,
  required super.child,
  super.key,
}) extends InheritedTheme {
  /// What of [chosen] shows at the table around [context].
  static PlayerLook lookAt(BuildContext context, PlayerLook chosen) {
    final table = context.dependOnInheritedWidgetOfExactType<TableLookScope>();
    if (table == null) return chosen;
    final TableLookScope(:looks, :bottomSeat) = table;
    if (looks == null) {
      final top = table.topLeader;
      final look = chosen
          .playing(table.bottomLeader, isMine: true)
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
                seat == bottomSeat ? table.bottomLeader : table.topLeader,
                isMine: isMine,
              )
        : look.withOther(
            looks[seat] ?? const MatchLook(),
            isMine: isMine,
            fileOf: (id) => table.pictures[lookPictureKey(seat, id)],
          );
    final bottom = give(chosen, bottomSeat, isMine: true);
    return give(
      bottom,
      bottomSeat.opponent,
      isMine: false,
    ).copyWith(isOneMat: false); // It would cover that of the other player.
  }

  @override
  bool updateShouldNotify(TableLookScope old) =>
      old.looks != looks ||
      old.pictures != pictures ||
      old.ownSeat != ownSeat ||
      old.bottomSeat != bottomSeat ||
      old.bottomLeader != bottomLeader ||
      old.topLeader != topLeader;

  @override
  Widget wrap(BuildContext context, Widget child) => TableLookScope(
    bottomSeat: bottomSeat,
    bottomLeader: bottomLeader,
    topLeader: topLeader,
    ownSeat: ownSeat,
    looks: looks,
    pictures: pictures,
    child: child,
  );
}
