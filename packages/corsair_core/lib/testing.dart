/// A small invented game, for the tests of all packages that show or run one.
library;

import 'dart:convert';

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
