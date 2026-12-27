part of 'game_rules.dart';

/// The rules file of the neutral game that comes with the app.
const builtInRulesJson = '''
{
  "format": 1,
  "id": "horizons",
  "name": "Horizons",
  "deck": {"minSize": 50, "copies": 4, "leaderColors": true, "empty": "losesAtOnce"},
  "setup": {"hand": 5, "mulligan": true, "chooseTurnOrder": true},
  "energy": {"max": 10, "attachedPower": 1000},
  "board": {"characters": 5, "whenFull": "replace"},
  "life": {"lose": "nextHit"},
  "combat": {"firstTurn": 3, "targets": ["leader", "restedCharacters"], "tieHits": true},
  "choices": {"takeOnlyTarget": true},
  "turn": {
    "start": "refresh",
    "phases": {
      "refresh": {
        "name": "Refresh",
        "auto": [{"do": "returnEnergy"}, {"do": "readyCards"}],
        "next": "draw"
      },
      "draw": {
        "name": "Draw",
        "auto": [{"do": "draw", "count": 1, "when": [{"kind": "turn", "min": 2}]}],
        "next": "energy"
      },
      "energy": {
        "name": "Energy",
        "auto": [
          {"do": "gainEnergy", "count": 1, "when": [{"kind": "turn", "max": 1}]},
          {"do": "gainEnergy", "count": 2, "when": [{"kind": "turn", "min": 2}]}
        ],
        "next": "main"
      },
      "main": {
        "name": "Main",
        "auto": [{"do": "trigger", "trigger": "yourTurnAura"}],
        "actions": ["play", "attach", "activate", "attack"],
        "next": "end"
      },
      "end": {
        "name": "End",
        "auto": [
          {"do": "trigger", "trigger": "endOfTurn"},
          {"do": "trigger", "trigger": "endOfOpponentTurn"}
        ],
        "next": "finish"
      }
    }
  },
  "attack": {
    "start": "declare",
    "phases": {
      "declare": {
        "name": "Attack",
        "auto": [
          {"do": "trigger", "trigger": "whenAttacking"},
          {"do": "trigger", "trigger": "onOpponentAttack"}
        ],
        "next": "block"
      },
      "block": {"name": "Block", "actions": ["block"], "next": "counter"},
      "counter": {"name": "Counter", "actions": ["counter"], "next": "damage"},
      "damage": {"name": "Damage", "auto": [{"do": "dealDamage"}], "next": "finish"}
    }
  }
}
''';
