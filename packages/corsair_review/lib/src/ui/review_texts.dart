/// `0.703` as `70%`.
String percent(double share) => '${(share * 100).round()}%';

/// [text] with a capital letter at the start.
String sentence(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
