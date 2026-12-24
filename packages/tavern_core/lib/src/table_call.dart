/// Why a guest calls the staff to their table.
enum TableCallKind {
  /// They want to ask or say something.
  waiter,

  /// They want to pay.
  bill;

  /// Parses a [TableCallKind] from its [name].
  static TableCallKind fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'kind', 'Unknown TableCallKind.'));
}
