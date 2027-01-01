import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';

/// One thing that the app can do.
@immutable
class const AppFeature({
  /// What to do, or what it is called.
  required final String name,

  /// What happens, and how to use it.
  required final String text,
});

/// What belongs together, below its [title].
@immutable
class const FeatureGroup({
  required final String title,

  /// Whether it is a part of the last group before it that is not.
  required final bool isPart,

  required final List<AppFeature> features,

  /// What to know about all of it, or nothing.
  final String about = '',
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
  static final _sentence = RegExp('^[A-Za-z"]');
  static final _date = RegExp(r'^\d{4}-\d\d-\d\d$');
  static final _word = RegExp(
    r'\b(?:Energy|Leaders?|Characters?|Events?|Stages?|Life|KO|'
    r'[Cc]ounters?|[Tt]rash|[Tt]riggers?)\b',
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
    // Of the group that is being read.
    var title = '';
    var isPart = false;
    var about = <String>[];
    var features = <AppFeature>[];
    void close() {
      if (title.isEmpty) return;
      groups.add(
        FeatureGroup(
          title: title,
          isPart: isPart,
          about: about.join(' '),
          features: features,
        ),
      );
    }

    for (final raw in markdown.split('\n')) {
      final line = raw.trimRight();
      if (_heading.firstMatch(line) case final match?) {
        if (match[2] == _owner) break;
        close();
        title = plain(match[2]!);
        isPart = match[1] == '###';
        about = [];
        features = [];
      } else if (title.isEmpty || line.isEmpty) {
        continue;
      } else if (line.startsWith('- ')) {
        final match = _entry.firstMatch(line);
        if (match == null) throw FormatException('No such entry', line);
        features.add(
          AppFeature(name: plain(match[1]!), text: plain(match[2]!)),
        );
      } else if (line.startsWith('| ')) {
        final cells = [for (final cell in line.split('|')) cell.trim()];
        if (cells.length != 6) throw FormatException('No such row', line);
        if (cells[4] == 'Since' || cells[4] == ':---') continue;
        if (!_date.hasMatch(cells[4])) throw FormatException('No date', line);
        features.add(
          AppFeature(
            name: plain(cells[1]),
            text: plain('${cells[3]}. (${cells[2]})'),
          ),
        );
      } else if (features.isEmpty && _sentence.hasMatch(line)) {
        about.add(plain(line));
      } else {
        throw FormatException('Neither an entry nor what is above them', line);
      }
    }
    close();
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
    'counter' => words.counter.toLowerCase(),
    'Counters' => '${words.counter}s',
    'counters' => '${words.counter}s'.toLowerCase(),
    'Trash' => words.trash,
    'trash' => words.trash.toLowerCase(),
    'Trigger' => words.trigger,
    'trigger' => words.trigger.toLowerCase(),
    'Triggers' => words.triggers,
    'triggers' => words.triggers.toLowerCase(),
    'Life' => words.life,
    'KO' => words.knockedOut,
    _ => word,
  };

  /// What is left of [groups] with each word of [search], in an entry or in the
  /// headings above it. A part keeps the heading that it stands below.
  static List<FeatureGroup> find(List<FeatureGroup> groups, String search) {
    final words = search.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    if (words.isEmpty) return groups;
    final found = <FeatureGroup>[];
    var above = '';
    FeatureGroup? missing;
    for (final group in groups) {
      if (!group.isPart) above = group.title;
      final left = FeatureGroup(
        title: group.title,
        isPart: group.isPart,
        about: group.about,
        features: [
          for (final feature in group.features)
            if ('$above ${group.title} ${feature.name} ${feature.text}'
                    .toLowerCase()
                case final all when words.every(all.contains))
              feature,
        ],
      );
      if (!group.isPart) missing = left;
      if (left.features.isEmpty) continue;
      if (group.isPart && missing != null) found.add(missing);
      missing = null;
      found.add(left);
    }
    return found;
  }
}
