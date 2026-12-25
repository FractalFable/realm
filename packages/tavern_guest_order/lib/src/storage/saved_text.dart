/// One text that stays after the page has loaded again, such as on the way back
/// from the payment page. How long depends on what opened it.
class SavedText {
  /// Creates a text that is kept through [read] and [write].
  const SavedText({required this.read, required this.write});

  /// Keeps the text until the app closes. For tests and previews.
  factory SavedText.inMemory([String? text]) {
    var kept = text;
    return SavedText(read: () => kept, write: (text) => kept = text);
  }

  /// The text that was written last, or `null`.
  final String? Function() read;

  /// Keeps a text instead of the last one.
  final void Function(String text) write;
}
