import 'dart:convert';
import 'dart:math';

/// 128 random bits as 22 URL-safe characters, which nobody can guess.
String randomCode() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}
