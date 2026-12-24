import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum StockStrings {
  en(
    title: 'Stock',
    loading: 'Loading',
    retry: 'Try again',
    stale: 'The connection is lost, so these numbers can be old.',
    emptyForAdmin: 'Nothing is counted yet. Add your kegs and bottles, and say which items on the menu they are for. Every order then takes from them.',
    empty: 'Nothing is counted yet. An admin can add kegs and bottles.',
    out: 'Out of stock',
    changeIt: 'Should be empty',
    low: 'Running low',
    taken: 'There is already something with this name.',
    changed: 'A colleague was faster. Look at the numbers again.',
    itemGone: 'One of these items is no longer on the menu. Remove it and save again.',
    gone: 'Somebody has deleted this already.',
    tooMany: 'That is too many.',
    unreachable: 'We could not reach the server. Please try again.',
    failed: 'Something went wrong. Please try again.',
  ),
  sl(
    title: 'Zaloga',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    stale: 'Povezava je prekinjena, zato so številke lahko stare.',
    emptyForAdmin: 'Nič še ni na seznamu. Dodajte sode in steklenice ter povejte, za kaj na meniju so. Vsako naročilo potem odšteje porabo.',
    empty: 'Nič še ni na seznamu. Sode in steklenice lahko doda skrbnik.',
    out: 'Zmanjkalo',
    changeIt: 'Moral bi biti prazen',
    low: 'Zmanjkuje',
    taken: 'Nekaj s tem imenom že obstaja.',
    changed: 'Nekdo je bil hitrejši. Znova poglejte številke.',
    itemGone: 'Nečesa od tega ni več na meniju. Odstranite in shranite znova.',
    gone: 'To je nekdo že izbrisal.',
    tooMany: 'To je preveč.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const StockStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.stale,
    required this.emptyForAdmin,
    required this.empty,
    required this.out,
    required this.changeIt,
    required this.low,
    required this.taken,
    required this.changed,
    required this.itemGone,
    required this.gone,
    required this.tooMany,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String stale;
  final String emptyForAdmin;
  final String empty;
  final String out;
  final String changeIt;
  final String low;
  final String taken;
  final String changed;
  final String itemGone;
  final String gone;
  final String tooMany;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static StockStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Writes [ml] in litres as people type it, such as `0.5`.
  String litres(int ml) {
    final text = (ml / 1000)
        .toStringAsFixed(3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return this == sl ? text.replaceAll('.', ',') : text;
  }

  /// Writes roughly how much [ml] is, such as `34.5 l`.
  String aboutLitres(int ml) => '${litres((ml / 100).round() * 100)} l';

  /// How many pieces or full containers there are, such as `2 full`.
  String inStock(StockItemDto item) => switch (this) {
    en => item.isPoured ? '${item.level.inStock} full' : _piecesEn(item),
    sl => item.isPoured ? 'Polnih: ${item.level.inStock}' : _piecesSl(item),
  };

  static String _piecesEn(StockItemDto item) =>
      item.level.inStock == 1 ? '1 piece' : '${item.level.inStock} pieces';

  static String _piecesSl(StockItemDto item) => 'Kosov: ${item.level.inStock}';

  /// What the open container still holds, such as `Open: 34.5 of 50 l`. It can
  /// be below zero in the estimate, but not in the keg.
  String open(StockItemDto item) {
    final containerMl = item.containerMl!;
    final about = (item.level.openMl / 100).round() * 100;
    final left = litres(about.clamp(0, containerMl));
    final size = litres(containerMl);
    return switch (this) {
      en => 'Open: $left of $size l',
      sl => 'Odprt: $left od $size l',
    };
  }

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors.containsKey('inStock') => changed,
    .conflict => taken,
    .notFound when error.fieldErrors.containsKey('uses') => itemGone,
    .notFound => gone,
    .validationFailed when error.fieldErrors.containsKey('count') => tooMany,
    _ => failed,
  };
}
