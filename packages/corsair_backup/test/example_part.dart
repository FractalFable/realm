import 'package:corsair_backup/corsair_backup.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Keeps a few words.
final class ExamplePart(@override final String name, var Set<String> words)
    implements BackupPart {
  /// Why it cannot be read.
  String? problem;

  @override
  String get label => 'Words of $name';

  @override
  Future<Result<Object?, String>> backUp() async => switch (problem) {
    final problem? => Err(problem),
    null => Ok(words.isEmpty ? null : [...words]),
  };

  @override
  String? describe(Object json) => '${(json as List).length} words of $name';

  @override
  Future<List<String>> restore(Object json) async {
    words = {...words, ...(json as List).cast<String>()};
    return ['$label are back.'];
  }
}
