/// `1 card` or `2 cards`. [many] is for a word that needs more than an `s`.
String counted(int count, String one, [String? many]) =>
    '$count ${count == 1 ? one : many ?? '${one}s'}';

/// A [share] of 1, such as `0.703`, as `70%`.
String percentText(double share) => '${(share * 100).round()}%';
