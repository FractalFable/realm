/// A file with text that the person has on their device.
class const TextFile({
  required final String name,

  /// What is in it, or `null` if it is no text or cannot be read.
  required final String? text,
});
