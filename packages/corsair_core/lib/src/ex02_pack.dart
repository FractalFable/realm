import 'ability.dart';
import 'card_catalog.dart';
import 'deck.dart';
import 'starter_pack.dart';

/// Pack identifier for the built-in zero-IP Tidebreak expansion pack.
const String ex02PackId = 'ex02-tides';

/// Semantic version of the built-in EX02 pack.
const String ex02PackVersion = '1.0.0';

/// Builds the neutral 40-card EX02 [CardPackManifest] showcasing `evasive`,
/// `steadfast`, the five new effect steps, and all four ability conditions.
CardPackManifest buildEx02PackManifest() => CardPackManifest(
  packId: ex02PackId,
  name: 'Tidebreak Expansion',
  version: ex02PackVersion,
  cards: [
    ..._buildWayfarerCards(),
    ..._buildCitadelCards(),
    ..._buildWildCards(),
  ],
  formats: [
    GameFormat(
      id: 'standard',
      name: 'Standard',
      packIds: const {starterPackId, ex02PackId},
    ),
    GameFormat(
      id: 'ex02-only',
      name: 'EX02 Block',
      packIds: const {ex02PackId},
    ),
  ],
);

/// Builds the default merged [CardCatalog] combining EX01 starter and EX02.
///
/// [customPack] adds the cards of whoever runs the server, and its name for the
/// resource, or it takes the place of both
/// ([CardPackManifest.replacesBuiltIn]). Throws [ArgumentError] if it has the
/// ID of a built-in card, or starter decks that do not fit.
CardCatalog buildDefaultCorsairCatalog({CardPackManifest? customPack}) =>
    CardCatalog.merge([
      if (customPack == null || !customPack.replacesBuiltIn) ...[
        buildStarterPackManifest(),
        buildEx02PackManifest(),
      ],
      ?customPack,
    ], resourceLabel: customPack?.resourceLabel);

/// The ID of the starter deck of EX02 in [builtInStarterDecks].
const String ex02StarterDeckId = 'ex02-tidebreak';

/// All built-in starter decks: one for each color, and the one of EX02.
final List<StarterDeck> builtInStarterDecks = List.unmodifiable([
  for (final color in CardColor.values)
    StarterDeck(id: color.name, deck: buildStarterDeck(color)),
  StarterDeck(id: ex02StarterDeckId, deck: buildEx02StarterDeck()),
]);

/// Builds a tournament-legal 50-card + 1 Leader EX02 starter [DeckList].
DeckList buildEx02StarterDeck() => DeckList(
  name: 'Tidebreak Wayfarers',
  leaderId: 'EX02-001',
  mainDeck: const [
    DeckEntry(cardId: 'EX02-003', count: 4),
    DeckEntry(cardId: 'EX02-004', count: 4),
    DeckEntry(cardId: 'EX02-005', count: 4),
    DeckEntry(cardId: 'EX02-006', count: 4),
    DeckEntry(cardId: 'EX02-007', count: 4),
    DeckEntry(cardId: 'EX02-008', count: 4),
    DeckEntry(cardId: 'EX02-009', count: 4),
    DeckEntry(cardId: 'EX02-010', count: 4),
    DeckEntry(cardId: 'EX02-011', count: 4),
    DeckEntry(cardId: 'EX02-012', count: 4),
    DeckEntry(cardId: 'EX02-013', count: 4),
    DeckEntry(cardId: 'EX02-014', count: 4),
    DeckEntry(cardId: 'EX02-015', count: 2),
  ],
);

CardDefinition _leader(
  String id,
  String name,
  Set<CardColor> colors,
  int life,
  List<String> traits,
  String text,
  List<CardAbility> abilities,
) => CardDefinition(
  id: id,
  name: name,
  type: .leader,
  colors: colors,
  power: 5000,
  life: life,
  traits: traits,
  effectText: text,
  abilities: abilities,
);

CardDefinition _char(
  String id,
  String name,
  CardColor color,
  int cost,
  int power,
  String trait, {
  int counter = 1000,
  Set<CardKeyword> kw = const {},
  String text = '',
  String trig = '',
  List<CardAbility> ab = const [],
}) => CardDefinition(
  id: id,
  name: name,
  type: .character,
  colors: {color},
  cost: cost,
  power: power,
  counter: counter,
  traits: [trait],
  keywords: kw,
  effectText: text,
  triggerText: trig,
  abilities: ab,
);

CardDefinition _event(
  String id,
  String name,
  CardColor color,
  int cost,
  String trait,
  String text,
  List<CardAbility> ab, {
  String trig = '',
}) => CardDefinition(
  id: id,
  name: name,
  type: .event,
  colors: {color},
  cost: cost,
  traits: [trait],
  effectText: text,
  triggerText: trig,
  abilities: ab,
);

CardDefinition _stage(
  String id,
  String name,
  CardColor color,
  int cost,
  String trait,
  String text,
  List<CardAbility> ab,
) => CardDefinition(
  id: id,
  name: name,
  type: .stage,
  colors: {color},
  cost: cost,
  traits: [trait],
  effectText: text,
  abilities: ab,
);

const _selfChar = TargetFilter(owner: .self, zone: .character);
const _oppCharLow = TargetFilter(
  owner: .opponent,
  zone: .character,
  maxCost: 3,
);
const _oppCharLowPow = TargetFilter(
  owner: .opponent,
  zone: .character,
  maxPower: 3000,
);
const _trashChar = TargetFilter(
  owner: .self,
  zone: .trash,
  cardTypes: {.character},
);
const _trashWayfarer = TargetFilter(
  owner: .self,
  zone: .trash,
  cardTypes: {.character},
  requiredTrait: 'Wayfarer',
);

List<CardDefinition> _buildWayfarerCards() => [
  _leader(
    'EX02-001',
    'Chartmaker Mara',
    const {.red, .blue},
    4,
    const ['Wayfarer'],
    '[When Attacking] If your Life is 3 or less, draw 1 then trash 1.',
    const [
      CardAbility(
        id: 'ex02_001_atk',
        trigger: .whenAttacking,
        conditions: [LifeAtMostCondition(3)],
        effects: [DrawThenTrashEffect(drawCount: 1, trashCount: 1)],
      ),
    ],
  ),
  _leader(
    'EX02-002',
    'Bastion Warden Kor',
    const {.black, .yellow},
    4,
    const ['Citadel'],
    '[Activate Main] If hand is 5 or less, grant a Character [Steadfast].',
    const [
      CardAbility(
        id: 'ex02_002_main',
        trigger: .activateMain,
        oncePerTurn: true,
        conditions: [HandAtMostCondition(5)],
        effects: [
          GrantKeywordEffect(
            target: _selfChar,
            keyword: .steadfast,
            duration: .untilStartOfNextTurn,
          ),
        ],
      ),
    ],
  ),
  _char(
    'EX02-003',
    'Skiff Runner',
    .red,
    1,
    2000,
    'Wayfarer',
    kw: const {.evasive},
    text: '[Evasive]',
  ),
  _char(
    'EX02-004',
    'Lantern Scout',
    .blue,
    1,
    2000,
    'Wayfarer',
    text: '[On Play] Draw 1, then trash 1 from hand.',
    ab: const [
      CardAbility(
        id: 'ex02_004_play',
        trigger: .onPlay,
        effects: [DrawThenTrashEffect(drawCount: 1, trashCount: 1)],
      ),
    ],
  ),
  _char(
    'EX02-005',
    'Anchor Guard',
    .red,
    2,
    3000,
    'Wayfarer',
    kw: const {.steadfast},
    text: '[Steadfast]',
  ),
  _char(
    'EX02-006',
    'Chart Courier',
    .blue,
    2,
    3000,
    'Wayfarer',
    text: '[On Play] Return up to 1 Wayfarer Character from trash to hand.',
    ab: const [
      CardAbility(
        id: 'ex02_006_play',
        trigger: .onPlay,
        effects: [ReturnFromTrashEffect(target: _trashWayfarer)],
      ),
    ],
  ),
  _char(
    'EX02-007',
    'Ember Helmsman',
    .red,
    3,
    4000,
    'Wayfarer',
    text: '[On Play] If you control 2+ Wayfarers, grant one [Evasive].',
    ab: const [
      CardAbility(
        id: 'ex02_007_play',
        trigger: .onPlay,
        conditions: [ControlsTraitCondition(trait: 'Wayfarer', minCount: 2)],
        effects: [
          GrantKeywordEffect(
            target: TargetFilter(
              owner: .self,
              zone: .character,
              requiredTrait: 'Wayfarer',
            ),
            keyword: .evasive,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  _char(
    'EX02-008',
    'Mist Diver',
    .blue,
    3,
    4000,
    'Wayfarer',
    kw: const {.evasive},
    text: '[Evasive] [On KO] Draw 1.',
    ab: const [
      CardAbility(
        id: 'ex02_008_ko',
        trigger: .onKO,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  _char(
    'EX02-009',
    'Reef Mechanic',
    .red,
    4,
    5000,
    'Wayfarer',
    counter: 0,
    text: '[On Play] Play a Wayfarer Character cost 2 or less from trash.',
    ab: const [
      CardAbility(
        id: 'ex02_009_play',
        trigger: .onPlay,
        effects: [PlayFromTrashEffect(maxCost: 2, requiredTrait: 'Wayfarer')],
      ),
    ],
  ),
  _char(
    'EX02-010',
    'Swell Captain',
    .blue,
    4,
    5000,
    'Wayfarer',
    kw: const {.steadfast},
    text: '[Steadfast] [When Attacking] Draw 1 if hand is 4 or less.',
    ab: const [
      CardAbility(
        id: 'ex02_010_atk',
        trigger: .whenAttacking,
        conditions: [HandAtMostCondition(4)],
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  _char(
    'EX02-011',
    'Breaker Striker',
    .red,
    5,
    6000,
    'Wayfarer',
    kw: const {.rush},
    text: '[Rush] [On Play] KO opponent Characters power 3000 or less.',
    ab: const [
      CardAbility(
        id: 'ex02_011_play',
        trigger: .onPlay,
        conditions: [OpponentCharactersAtLeastCondition(2)],
        effects: [KoAllEffect(target: _oppCharLowPow)],
      ),
    ],
  ),
  _char(
    'EX02-012',
    'Beacon Keeper',
    .blue,
    2,
    2000,
    'Wayfarer',
    counter: 2000,
    kw: const {.blocker},
    text: '[Blocker]',
    trig: '[Trigger] Draw 1.',
    ab: const [
      CardAbility(
        id: 'ex02_012_trig',
        trigger: .lifeTrigger,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  _event(
    'EX02-013',
    'Squall Sweep',
    .red,
    3,
    'Wayfarer',
    '[Main] KO all opponent Characters cost 3 or less.',
    const [
      CardAbility(
        id: 'ex02_013_main',
        trigger: .onPlay,
        effects: [KoAllEffect(target: _oppCharLow)],
      ),
      CardAbility(
        id: 'ex02_013_trig',
        trigger: .lifeTrigger,
        effects: [DrawCardsEffect(1)],
      ),
    ],
    trig: '[Trigger] Draw 1.',
  ),
  _event(
    'EX02-014',
    'Tide Recollection',
    .blue,
    2,
    'Wayfarer',
    '[Main] Return up to 2 Characters from trash to hand.',
    const [
      CardAbility(
        id: 'ex02_014_main',
        trigger: .onPlay,
        effects: [ReturnFromTrashEffect(target: _trashChar, maxTargets: 2)],
      ),
    ],
  ),
  _stage(
    'EX02-015',
    'Signal Buoy',
    .blue,
    1,
    'Wayfarer',
    '[Activate Main] Rest self: draw 1, then trash 1.',
    const [
      CardAbility(
        id: 'ex02_015_main',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestSelfCost()],
        effects: [DrawThenTrashEffect(drawCount: 1, trashCount: 1)],
      ),
    ],
  ),
  _char(
    'EX02-016',
    'Cinder Corsair',
    .red,
    2,
    3000,
    'Wayfarer',
    counter: 2000,
    text: '[On Play] If Life is 2 or less, gain +2000 power this turn.',
    ab: const [
      CardAbility(
        id: 'ex02_016_play',
        trigger: .onPlay,
        conditions: [LifeAtMostCondition(2)],
        effects: [
          ModifyPowerEffect(
            target: _selfChar,
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  _char(
    'EX02-017',
    'Hull Sprinter',
    .red,
    4,
    5000,
    'Wayfarer',
    kw: const {.evasive, .rush},
    text: '[Evasive] [Rush]',
  ),
  _event(
    'EX02-018',
    'Slipstream Call',
    .blue,
    1,
    'Wayfarer',
    '[Main] Grant up to 1 Character [Evasive] this turn.',
    const [
      CardAbility(
        id: 'ex02_018_main',
        trigger: .onPlay,
        effects: [
          GrantKeywordEffect(
            target: _selfChar,
            keyword: .evasive,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
];

List<CardDefinition> _buildCitadelCards() => [
  _char(
    'EX02-019',
    'Gate Sentry',
    .black,
    1,
    2000,
    'Citadel',
    kw: const {.steadfast},
    text: '[Steadfast]',
  ),
  _char(
    'EX02-020',
    'Sun Herald',
    .yellow,
    1,
    2000,
    'Citadel',
    kw: const {.evasive},
    text: '[Evasive]',
  ),
  _char(
    'EX02-021',
    'Archivist Vela',
    .black,
    2,
    3000,
    'Citadel',
    text: '[On Play] Return up to 1 Character from trash to hand.',
    ab: const [
      CardAbility(
        id: 'ex02_021_play',
        trigger: .onPlay,
        effects: [ReturnFromTrashEffect(target: _trashChar)],
      ),
    ],
  ),
  _char(
    'EX02-022',
    'Dawn Scribe',
    .yellow,
    2,
    3000,
    'Citadel',
    text: '[On Play] Draw 1, then trash 1 from hand.',
    ab: const [
      CardAbility(
        id: 'ex02_022_play',
        trigger: .onPlay,
        effects: [DrawThenTrashEffect(drawCount: 1, trashCount: 1)],
      ),
    ],
  ),
  _char(
    'EX02-023',
    'Ironwall Knight',
    .black,
    3,
    4000,
    'Citadel',
    kw: const {.steadfast, .blocker},
    text: '[Steadfast] [Blocker]',
  ),
  _char(
    'EX02-024',
    'Amber Courier',
    .yellow,
    3,
    4000,
    'Citadel',
    text: '[On Play] If Life is 3 or less, recover 1 Life from deck.',
    ab: const [
      CardAbility(
        id: 'ex02_024_play',
        trigger: .onPlay,
        conditions: [LifeAtMostCondition(3)],
        effects: [RecoverLifeFromDeckEffect(1)],
      ),
    ],
  ),
  _char(
    'EX02-025',
    'Crypt Engineer',
    .black,
    4,
    5000,
    'Citadel',
    counter: 0,
    text: '[On Play] Play a Black Character cost 3 or less from trash.',
    ab: const [
      CardAbility(
        id: 'ex02_025_play',
        trigger: .onPlay,
        effects: [PlayFromTrashEffect(maxCost: 3, requiredColor: .black)],
      ),
    ],
  ),
  _char(
    'EX02-026',
    'Solstice Paladin',
    .yellow,
    4,
    5000,
    'Citadel',
    text: '[On Play] Grant a Character [Steadfast] until next turn.',
    ab: const [
      CardAbility(
        id: 'ex02_026_play',
        trigger: .onPlay,
        effects: [
          GrantKeywordEffect(
            target: _selfChar,
            keyword: .steadfast,
            duration: .untilStartOfNextTurn,
          ),
        ],
      ),
    ],
  ),
  _char(
    'EX02-027',
    'Citadel Tactician',
    .black,
    5,
    6000,
    'Citadel',
    text: '[On Play] If opponent has 3+ Characters, KO all cost 3 or less.',
    ab: const [
      CardAbility(
        id: 'ex02_027_play',
        trigger: .onPlay,
        conditions: [OpponentCharactersAtLeastCondition(3)],
        effects: [KoAllEffect(target: _oppCharLow)],
      ),
    ],
  ),
  _char(
    'EX02-028',
    'Chime Oracle',
    .yellow,
    2,
    2000,
    'Citadel',
    counter: 2000,
    trig: '[Trigger] Draw 1.',
    ab: const [
      CardAbility(
        id: 'ex02_028_trig',
        trigger: .lifeTrigger,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  _char(
    'EX02-029',
    'Stone Watchman',
    .black,
    3,
    4000,
    'Citadel',
    counter: 2000,
    text: '[On KO] Draw 1.',
    ab: const [
      CardAbility(
        id: 'ex02_029_ko',
        trigger: .onKO,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  _event(
    'EX02-030',
    'Vault Recall',
    .black,
    2,
    'Citadel',
    '[Main] Play a Citadel Character cost 2 or less from trash.',
    const [
      CardAbility(
        id: 'ex02_030_main',
        trigger: .onPlay,
        effects: [PlayFromTrashEffect(maxCost: 2, requiredTrait: 'Citadel')],
      ),
    ],
  ),
  _event(
    'EX02-031',
    'Radiant Decree',
    .yellow,
    2,
    'Citadel',
    '[Main] If you control a Citadel Character, draw 2 then trash 1.',
    const [
      CardAbility(
        id: 'ex02_031_main',
        trigger: .onPlay,
        conditions: [ControlsTraitCondition(trait: 'Citadel')],
        effects: [DrawThenTrashEffect(drawCount: 2, trashCount: 1)],
      ),
    ],
  ),
  _event(
    'EX02-032',
    'Ash Collapse',
    .black,
    4,
    'Citadel',
    '[Main] KO all opponent Characters power 3000 or less.',
    const [
      CardAbility(
        id: 'ex02_032_main',
        trigger: .onPlay,
        effects: [KoAllEffect(target: _oppCharLowPow)],
      ),
    ],
  ),
  _event(
    'EX02-033',
    'Sanctum Ward',
    .yellow,
    1,
    'Citadel',
    '[Counter] Grant up to 1 Character [Steadfast] this battle.',
    const [
      CardAbility(
        id: 'ex02_033_ctr',
        trigger: .counter,
        effects: [
          GrantKeywordEffect(
            target: _selfChar,
            keyword: .steadfast,
            duration: .thisBattle,
          ),
        ],
      ),
    ],
  ),
  _stage(
    'EX02-034',
    'Citadel Keep',
    .black,
    2,
    'Citadel',
    '[Activate Main] Rest self: return 1 Character from trash to hand.',
    const [
      CardAbility(
        id: 'ex02_034_main',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestSelfCost()],
        effects: [ReturnFromTrashEffect(target: _trashChar)],
      ),
    ],
  ),
];

List<CardDefinition> _buildWildCards() => [
  _char(
    'EX02-035',
    'Canopy Stalker',
    .green,
    2,
    3000,
    'Wilds',
    kw: const {.evasive},
    text: '[Evasive]',
  ),
  _char(
    'EX02-036',
    'Bramble Sentinel',
    .green,
    3,
    4000,
    'Wilds',
    kw: const {.steadfast},
    text: '[Steadfast] [On Play] Rest 1 opponent Character cost 3 or less.',
    ab: const [
      CardAbility(
        id: 'ex02_036_play',
        trigger: .onPlay,
        effects: [RestTargetEffect(target: _oppCharLow)],
      ),
    ],
  ),
  _char(
    'EX02-037',
    'Rift Alchemist',
    .purple,
    2,
    3000,
    'Foundry',
    text: '[On Play] Draw 1, then trash 1 from hand.',
    ab: const [
      CardAbility(
        id: 'ex02_037_play',
        trigger: .onPlay,
        effects: [DrawThenTrashEffect(drawCount: 1, trashCount: 1)],
      ),
    ],
  ),
  _char(
    'EX02-038',
    'Anvil Reclaimer',
    .purple,
    4,
    5000,
    'Foundry',
    counter: 0,
    text: '[On Play] Play a Foundry Character cost 2 or less from trash.',
    ab: const [
      CardAbility(
        id: 'ex02_038_play',
        trigger: .onPlay,
        effects: [PlayFromTrashEffect(maxCost: 2, requiredTrait: 'Foundry')],
      ),
    ],
  ),
  _event(
    'EX02-039',
    'Vine Mantle',
    .green,
    1,
    'Wilds',
    '[Main] Grant up to 1 Character [Evasive] this turn.',
    const [
      CardAbility(
        id: 'ex02_039_main',
        trigger: .onPlay,
        effects: [
          GrantKeywordEffect(
            target: _selfChar,
            keyword: .evasive,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  _event(
    'EX02-040',
    'Forged Resolve',
    .purple,
    2,
    'Foundry',
    '[Main] If hand is 4 or less, return 1 Character from trash to hand.',
    const [
      CardAbility(
        id: 'ex02_040_main',
        trigger: .onPlay,
        conditions: [HandAtMostCondition(4)],
        effects: [ReturnFromTrashEffect(target: _trashChar)],
      ),
    ],
  ),
];
