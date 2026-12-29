/// What the tests of several packages need: a small invented game, and what goes
/// wrong when a match is sent to a page.
library;

import 'dart:convert';
import 'dart:math';

import 'corsair_core.dart';

/// Its pack as JSON, with [changes] in place of its fields. `null` leaves a
/// field out.
Map<String, Object?> lanternPackJson([
  Map<String, Object?> changes = const {},
]) =>
    {...jsonDecode(_lanternPack) as Map<String, Object?>, ...changes}
      ..removeWhere((_, value) => value == null);

/// Its pack. See [lanternPackJson].
CardPackManifest lanternPack([Map<String, Object?> changes = const {}]) =>
    CardPackManifest.parse(jsonEncode(lanternPackJson(changes)));

/// What would go wrong if a server sent [state] to a page that has [catalog],
/// or `null`. A page ends an online match if a card is missing.
String? sendingProblem(GameState state, CardCatalog catalog) {
  for (final role in ViewerRole.values) {
    final sent = jsonEncode(projectGameState(state, role).toJson());
    final got = ProjectedGameState.fromJson(
      jsonDecode(sent) as Map<String, Object?>,
    );
    final again = jsonEncode(got.toJson());
    if (again != sent) {
      final at = Iterable<int>.generate(sent.length).firstWhere(
        (i) => i >= again.length || again[i] != sent[i],
        orElse: () => sent.length,
      );
      String near(String json) => json.substring(
        min(max(0, at - 60), json.length),
        min(at + 60, json.length),
      );
      return '${role.name} gets another match than the server sent:\n'
          '    sent ${near(sent)}\n'
          '    got  ${near(again)}';
    }
    final unknown = got.unknownCards(catalog);
    if (unknown.isNotEmpty) {
      return '${role.name} would look for cards that do not exist: '
          '${unknown.join(', ')}';
    }
  }
  return null;
}

/// It differs from the built-in game wherever it can: two chances to play cards
/// around a phase only for attacks, a hand limit, no blocks or counters,
/// attackers that can fall, no Energy on cards, and words of its own.
const _lanternPack = '''
{
  "packId": "lanterns",
  "name": "Lanterns",
  "version": "1",
  "rules": {
    "format": 1,
    "id": "lanterns",
    "name": "Lantern Duel",
    "words": {
      "energy": "Oil",
      "character": "Ally",
      "characters": "Allies",
      "life": "Wick",
      "trash": "Ashes"
    },
    "keywordNames": {"rush": "Swift"},
    "deck": {"minSize": 20, "maxSize": 24, "copies": 5, "empty": "losesOnDraw"},
    "setup": {"hand": 4, "extraForSecond": 1},
    "energy": {"max": 6},
    "board": {"characters": 3, "whenFull": "refuse"},
    "life": {"amount": 3, "lose": "atZero"},
    "combat": {
      "firstTurn": 2,
      "targets": ["leader", "restedCharacters", "activeCharacters"],
      "whenPlayed": true,
      "weakerAttackerFalls": true
    },
    "turn": {
      "start": "dawn",
      "phases": {
        "dawn": {
          "auto": [
            {"do": "readyCards"},
            {"do": "returnEnergy"},
            {"do": "gainEnergy", "count": 1},
            {"do": "draw", "count": 2}
          ],
          "next": "plans"
        },
        "plans": {
          "name": "Plans",
          "actions": ["play", "activate"],
          "next": [
            {"to": "clash", "when": [{"kind": "turn", "min": 2}]},
            {"to": "dusk"}
          ]
        },
        "clash": {"name": "Clash", "actions": ["attack"], "next": "regroup"},
        "regroup": {"actions": ["play"], "next": "dusk"},
        "dusk": {
          "auto": [
            {"do": "trigger", "trigger": "endOfTurn"},
            {"do": "discardDownTo", "count": 5}
          ],
          "next": "finish"
        }
      }
    },
    "attack": {
      "start": "strike",
      "phases": {
        "strike": {
          "auto": [
            {"do": "trigger", "trigger": "whenAttacking"},
            {"do": "dealDamage"}
          ],
          "next": "finish"
        }
      }
    }
  },
  "cards": [
    {"id": "KEEPER", "name": "Keeper", "type": "leader", "colors": ["red"], "power": 3, "life": 9},
    {"id": "WARDEN", "name": "Warden", "type": "leader", "colors": ["blue"], "power": 4, "life": 9},
    {"id": "MOTH", "name": "Moth", "type": "character", "colors": ["red"], "cost": 0, "power": 1},
    {"id": "SPARK", "name": "Spark", "type": "character", "colors": ["red"], "cost": 1, "power": 3},
    {"id": "GLOW", "name": "Glow", "type": "character", "colors": ["blue"], "cost": 1, "power": 4},
    {"id": "BLAZE", "name": "Blaze", "type": "character", "colors": ["red"], "cost": 2, "power": 6}
  ],
  "starterDecks": [
    {
      "id": "lights",
      "name": "Lights",
      "leaderId": "KEEPER",
      "mainDeck": [
        {"cardId": "MOTH", "count": 5},
        {"cardId": "SPARK", "count": 5},
        {"cardId": "GLOW", "count": 5},
        {"cardId": "BLAZE", "count": 5}
      ]
    },
    {
      "id": "shades",
      "name": "Shades",
      "leaderId": "WARDEN",
      "mainDeck": [
        {"cardId": "MOTH", "count": 5},
        {"cardId": "SPARK", "count": 5},
        {"cardId": "GLOW", "count": 5},
        {"cardId": "BLAZE", "count": 5}
      ]
    }
  ]
}
''';
