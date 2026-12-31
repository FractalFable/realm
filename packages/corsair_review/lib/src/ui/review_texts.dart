import 'package:corsair_core/corsair_core.dart';

/// `1 decision`, `2 decisions`.
String decisions(int count) => counted(count, 'decision');

/// [text] with a capital letter at the start.
String sentence(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
