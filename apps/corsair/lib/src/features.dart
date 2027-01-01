import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';

/// One thing that the app can do.
@immutable
class const AppFeature({
  /// What to do, or what it is called.
  required final String name,

  /// What happens, and how to use it.
  required final String text,
}) {
  /// Whether it has each of [words], which are in lowercase.
  bool has(Iterable<String> words) {
    final all = '$name $text'.toLowerCase();
    return words.every(all.contains);
  }
}

/// What belongs together, below its [title].
@immutable
class const FeatureGroup({
  required final String title,

  /// Whether it is a part of the last group before it that is not.
  required final bool isPart,

  required final List<AppFeature> features,
});

/// The list of features, from the file `features.md` of this app.
///
/// That file is for people who read the code, too: what stands before its first
/// heading and what only the owner of a server can do is not for players.
abstract final class AppFeatures {
  /// Where the build puts the list.
  static const asset = 'features.md';

  /// The heading of what is not for players.
  static const _owner = 'For the Owner of a Server';

  static final _heading = RegExp(r'^(##|###) (.+)$');
  static final _entry = RegExp(r'^- (.+?): (.+?) \(\d{4}-\d\d-\d\d\)$');
  static final _date = RegExp(r'^\d{4}-\d\d-\d\d$');
  static final _word = RegExp(
    r'\b(?:Energy|Leaders?|Characters?|Events?|Stages?|Counter|Life)\b',
  );

  /// Reads [markdown], with the [words] of the cards. Throws a
  /// [FormatException] for an entry that has another form than the others.
  static List<FeatureGroup> parse(
    String markdown, {
    GameWords words = const GameWords(),
  }) {
    String plain(String text) => text
        .replaceAll(RegExp(r'\*\*|`'), '')
        .replaceAllMapped(_word, (match) => _wordOf(words, match[0]!));

    final groups = <FeatureGroup>[];
    for (final raw in markdown.split('\n')) {
      final line = raw.trimRight();
      if (_heading.firstMatch(line) case final match?) {
        if (match[2] == _owner) break;
        groups.add(
          FeatureGroup(
            title: plain(match[2]!),
            isPart: match[1] == '###',
            features: <AppFeature>[], // ignore: prefer_const_literals_to_create_immutables, filled below
          ),
        );
      } else if (groups.isEmpty) {
        continue;
      } else if (line.startsWith('- ')) {
        final match = _entry.firstMatch(line);
        if (match == null) throw FormatException('No such entry', line);
        groups.last.features.add(
          AppFeature(name: plain(match[1]!), text: plain(match[2]!)),
        );
      } else if (line.startsWith('| ')) {
        final cells = [for (final cell in line.split('|')) cell.trim()];
        if (cells.length != 6) throw FormatException('No such row', line);
        if (!_date.hasMatch(cells[4])) continue; // The top of the table.
        groups.last.features.add(
          AppFeature(
            name: plain(cells[1]),
            text: plain('${cells[3]}. (${cells[2]})'),
          ),
        );
      }
    }
    return groups;
  }

  static String _wordOf(GameWords words, String word) => switch (word) {
    'Energy' => words.energy,
    'Leader' => words.leader,
    'Leaders' => words.leaders,
    'Character' => words.character,
    'Characters' => words.characters,
    'Event' => words.event,
    'Events' => words.events,
    'Stage' => words.stage,
    'Stages' => words.stages,
    'Counter' => words.counter,
    'Life' => words.life,
    _ => word,
  };

  /// What is left of [groups] with each word of [search]. A part keeps the
  /// heading that it stands below.
  static List<FeatureGroup> find(List<FeatureGroup> groups, String search) {
    final words = search.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    if (words.isEmpty) return groups;
    final found = <FeatureGroup>[];
    FeatureGroup? above;
    for (final group in groups) {
      final left = FeatureGroup(
        title: group.title,
        isPart: group.isPart,
        features: [
          for (final feature in group.features)
            if (feature.has(words)) feature,
        ],
      );
      if (!group.isPart) above = left;
      if (left.features.isEmpty) continue;
      if (group.isPart && above != null) found.add(above);
      above = null;
      found.add(left);
    }
    return found;
  }
}
