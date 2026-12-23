import 'one_line.dart';

/// The most different items that one order can have.
const maxOrderLines = 50;

/// The most pieces of one item in an order. It catches typing mistakes.
const maxOrderQuantity = 50;

/// The most characters that a guest's note can have.
const maxOrderNoteLength = 300;

/// [input] as it is stored with an order: `null` if there is no visible text.
/// Line breaks become spaces, and characters that nobody sees go away.
String? normalizeOrderNote(String input) {
  final note = input
      .replaceAll(_space, ' ')
      .replaceAll(misleadingCharacters, '')
      .replaceAll(_halfCharacter, '')
      .trim();
  return hasVisibleText(note) ? note : null;
}

/// Whether a note from [normalizeOrderNote] is short enough.
bool isOrderNoteShort(String note) => note.runes.length <= maxOrderNoteLength;

final _space = RegExp(r'[\s\u0085]+');

/// Half of an emoji, which Postgres refuses.
final _halfCharacter = RegExp(r'[\ud800-\udfff]', unicode: true);

/// Where an order stands.
enum OrderStatus {
  /// The guest has sent it, and nobody has looked at it yet.
  placed,

  /// Staff are working on it.
  accepted,

  /// It can go to the table.
  ready,

  /// The guest has it.
  served,

  /// It will not be made.
  cancelled;

  /// Parses an [OrderStatus] from its [name].
  static OrderStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'status', 'Unknown OrderStatus.'));

  /// Whether nothing happens to the order any more.
  bool get isFinal => this == served || this == cancelled;

  /// Whether staff can move an order from here to [next]. They can skip steps,
  /// because a drink that is poured at once never waits as ready.
  bool canBecome(OrderStatus next) => !isFinal && next.index > index;
}
