/// `0.703` as `70%`.
String percent(double share) => '${(share * 100).round()}%';

/// `1 decision`, `2 decisions`.
String decisions(int count) => '$count decision${count == 1 ? '' : 's'}';

/// [text] with a capital letter at the start.
String sentence(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
