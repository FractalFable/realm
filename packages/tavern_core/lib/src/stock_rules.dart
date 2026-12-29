import 'package:meta/meta.dart';

import 'one_line.dart';

/// The most characters that the name of something in stock can have.
const maxStockNameLength = 60;

/// The most pieces or full containers that staff can enter at once. It catches
/// typing mistakes.
const maxStockCount = 100000;

/// The biggest keg or bottle, in millilitres.
const maxContainerMl = 1000000;

/// The most that one serving can take, in pieces or millilitres.
const maxStockUse = 10000;

/// [input] as it is stored for something in stock, or `null` if it is too long,
/// looks blank, or has characters that could make it look like another name.
String? normalizeStockName(String input) =>
    normalizeLine(input, maxLength: maxStockNameLength);

/// Whether the venue can want [fillTo] pieces or full containers of something
/// that runs low at [lowAt]. With fewer, it would run low again at once.
bool isStockTarget(int fillTo, {required int lowAt}) =>
    isStockCount(fillTo) && fillTo > lowAt;

/// Whether [count] can be a number of pieces or full containers.
bool isStockCount(int count) => count >= 0 && count <= maxStockCount;

/// Whether a keg or bottle can hold [ml] millilitres.
bool isContainerSize(int ml) => ml > 0 && ml <= maxContainerMl;

/// Whether one serving can take [amount] pieces or millilitres.
bool isStockUse(int amount) => amount > 0 && amount <= maxStockUse;

/// How much there is of something, by what was counted and sold.
///
/// It is an estimate: guests can order more than anybody counted, and a keg can
/// hold more than it should. So both numbers can be negative.
@immutable
class const StockLevel({
  /// How many pieces there are, or how many full containers besides the open
  /// one.
  required final int inStock,

  /// What the open container still holds, in millilitres. 0 for pieces.
  final int openMl = 0,
}) {
  /// Whether nothing is left to sell. An empty keg with a full one behind it
  /// only has to be changed.
  bool get isOut => inStock <= 0 && openMl <= 0;

  @override
  bool operator ==(Object other) =>
      other is StockLevel && other.inStock == inStock && other.openMl == openMl;

  @override
  int get hashCode => Object.hash(inStock, openMl);

  @override
  String toString() => 'StockLevel($inStock, $openMl ml open)';
}
