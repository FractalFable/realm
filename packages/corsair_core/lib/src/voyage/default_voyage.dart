import '../ability.dart';
import '../card_catalog.dart';
import '../ex02_pack.dart';
import '../starter_pack.dart';
import 'card_upgrade.dart';
import 'voyage_content.dart';

/// What voyages bring if no pack says otherwise.
final VoyageContent defaultVoyage = VoyageContent(
  cards: _customCards,
  treasures: defaultTreasures,
  encounters: defaultEncounters,
  opponents: [
    for (final (color, name, text) in const [
      (CardColor.red, 'Rookie Raider', 'Attacks first and thinks later.'),
      (CardColor.green, 'Reef Warden', 'Nobody passes the reef for free.'),
      (CardColor.blue, 'Guild Agent', 'Always holds one card more.'),
      (CardColor.purple, 'Forge Hand', 'Burns through Energy like coal.'),
      (CardColor.black, 'Night Watch', 'Waits for your mistake.'),
      (CardColor.yellow, 'Sun Pilgrim', 'Finds strength in every wound.'),
    ])
      VoyageOpponent(
        id: 'fight-${color.name}',
        name: name,
        leaderId: buildStarterDeck(color).leaderId,
        text: text,
        deck: buildStarterDeck(color).mainDeck,
      ),
    VoyageOpponent(
      id: 'fight-wayfarer',
      name: 'Lost Wayfarer',
      leaderId: 'EX02-001',
      text: 'Has seen every coast twice.',
      deck: buildEx02StarterDeck().mainDeck,
    ),
    const VoyageOpponent(
      id: 'elite-bastion',
      name: 'Bastion Breaker',
      leaderId: 'EX02-002',
      kind: .elite,
      text: 'Carries a wall on each shoulder.',
      treasures: ['buckler'],
    ),
    VoyageOpponent(
      id: 'elite-navigator',
      name: 'The Navigator',
      leaderId: 'EX02-001',
      kind: .elite,
      text: 'Knows where you will be next.',
      deck: buildEx02StarterDeck().mainDeck,
      treasures: const ['compass'],
    ),
    for (final (color, id, name, text, treasure) in const [
      (
        CardColor.red,
        'elite-powder',
        'Powder Twins',
        'One lights the fuse, the other laughs.',
        'drum',
      ),
      (
        CardColor.blue,
        'elite-broker',
        'The Broker',
        'Has already sold your ship.',
        'quill',
      ),
    ])
      VoyageOpponent(
        id: id,
        name: name,
        leaderId: buildStarterDeck(color).leaderId,
        kind: .elite,
        text: text,
        deck: buildStarterDeck(color).mainDeck,
        treasures: [treasure],
      ),
    for (final (sea, color, id, name, text, treasures) in const [
      (
        1,
        CardColor.green,
        'boss-harbormaster',
        'Old Harbormaster',
        'Every ship pays the toll.',
        ['lantern'],
      ),
      (
        1,
        CardColor.red,
        'boss-gull',
        'Captain Red Gull',
        'The first name on every wanted poster.',
        ['whetstone'],
      ),
      (
        2,
        CardColor.purple,
        'boss-clockwork',
        'Clockwork Admiral',
        'Winds itself up a little more each turn.',
        ['storm-engine'],
      ),
      (
        2,
        CardColor.blue,
        'boss-mirror',
        'Lady of Mirrors',
        'You never fight only one of her.',
        ['twin-masts'],
      ),
      (
        3,
        CardColor.black,
        'boss-drowned',
        'The Drowned King',
        'His crew cannot die a second time.',
        ['figurehead', 'anchor'],
      ),
      (
        3,
        CardColor.yellow,
        'boss-dawn',
        'Tyrant of Dawn',
        'The sun rises when he allows it.',
        ['crown', 'tide-clock'],
      ),
    ])
      VoyageOpponent(
        id: id,
        name: name,
        leaderId: buildStarterDeck(color).leaderId,
        kind: .boss,
        sea: sea,
        text: text,
        deck: buildStarterDeck(color).mainDeck,
        treasures: treasures,
      ),
  ],
);

const _ownFighter = TargetFilter(owner: .self, zone: .leaderOrCharacter);
const _enemy = TargetFilter(owner: .opponent, zone: .character);

/// Treasures that work with any cards.
const List<Treasure> defaultTreasures = [
  Treasure(
    id: 'compass',
    name: 'Brass Compass',
    text: 'Start each fight with 1 more card.',
    extraCards: 1,
  ),
  Treasure(
    id: 'battery',
    name: 'Spare Cell',
    text: 'Start each fight with 1 Energy.',
    extraEnergy: 1,
  ),
  Treasure(
    id: 'cargo-hold',
    name: 'Deep Cargo Hold',
    text: 'Start each fight with 1 Energy, and have up to 4 more.',
    extraEnergy: 1,
    moreEnergy: 4,
  ),
  Treasure(
    id: 'lantern',
    name: 'Storm Lantern',
    text: 'Your Leader has +1 Life.',
    leader: CardUpgrade(
      id: 'lantern',
      name: 'Storm Lantern',
      text: '+1 Life.',
      life: 1,
    ),
  ),
  Treasure(
    id: 'whetstone',
    name: 'Whetstone',
    text: 'Characters with a cost of 2 or less have +1000 power.',
    cards: CardUpgrade(
      id: 'whetstone',
      name: 'Whetstone',
      text: '+1000 power.',
      power: 1000,
    ),
    matcher: CardMatcher(type: .character, maxCost: 2),
  ),
  Treasure(
    id: 'buckler',
    name: 'Buckler',
    text: 'Characters with a cost of 4 or more have Counter +1000.',
    cards: CardUpgrade(
      id: 'buckler',
      name: 'Buckler',
      text: 'Counter +1000.',
      counter: 1000,
    ),
    matcher: CardMatcher(type: .character, minCost: 4),
  ),
  Treasure(
    id: 'quill',
    name: 'Swift Quill',
    text: 'Events cost 1 less.',
    cards: CardUpgrade(
      id: 'quill',
      name: 'Swift Quill',
      text: 'Costs 1 less.',
      cost: -1,
    ),
    matcher: CardMatcher(type: .event),
  ),
  Treasure(
    id: 'anchor',
    name: 'Iron Anchor',
    text:
        'Characters with a cost of 5 or more have [Steadfast]: effects '
        'cannot K.O. them.',
    cards: CardUpgrade(
      id: 'anchor',
      name: 'Iron Anchor',
      text: '[Steadfast]',
      keywords: {.steadfast},
    ),
    matcher: CardMatcher(type: .character, minCost: 5),
  ),
  Treasure(
    id: 'drum',
    name: 'War Drum',
    text:
        'Your Leader can, once per turn, give your Leader or a Character '
        '+1000 power during this turn.',
    leader: CardUpgrade(
      id: 'drum',
      name: 'War Drum',
      text:
          '[Activate: Main] [Once Per Turn] Give up to 1 of your Leader or '
          'Characters +1000 power during this turn.',
      abilities: [
        CardAbility(
          id: 'voyage_drum',
          trigger: .activateMain,
          oncePerTurn: true,
          effects: [
            ModifyPowerEffect(
              target: _ownFighter,
              delta: 1000,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
  ),
  Treasure(
    id: 'net',
    name: 'Weighted Net',
    text:
        "When your Leader attacks, one of your opponent's Characters gets "
        '-1000 power during this turn.',
    leader: CardUpgrade(
      id: 'net',
      name: 'Weighted Net',
      text:
          "[When Attacking] Give up to 1 of your opponent's Characters -1000 "
          'power during this turn.',
      abilities: [
        CardAbility(
          id: 'voyage_net',
          trigger: .whenAttacking,
          effects: [
            ModifyPowerEffect(
              target: _enemy,
              delta: -1000,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
  ),
  Treasure(
    id: 'charts',
    name: 'Old Charts',
    text: 'Your Leader can, once per turn, rest 2 Energy to draw a card.',
    leader: CardUpgrade(
      id: 'charts',
      name: 'Old Charts',
      text:
          '[Activate: Main] [Once Per Turn] You may rest 2 Energy: Draw 1 '
          'card.',
      abilities: [
        CardAbility(
          id: 'voyage_charts',
          trigger: .activateMain,
          oncePerTurn: true,
          costs: [RestEnergyCost(2)],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
  ),
  Treasure(
    id: 'purse',
    name: 'Heavy Purse',
    text: 'You get 90 gold.',
    gold: 90,
  ),
  Treasure(
    id: 'tollbook',
    name: 'Toll Book',
    text: 'You get 12 more gold after each fight.',
    goldPerFight: 12,
  ),
  Treasure(
    id: 'spyglass',
    name: 'Spyglass',
    text: 'You choose from 1 more card after each fight.',
    extraOffers: 1,
  ),
  Treasure(
    id: 'storm-engine',
    name: 'Storm Engine',
    text: 'Start each fight with 2 Energy.',
    isRare: true,
    extraEnergy: 2,
  ),
  Treasure(
    id: 'maelstrom',
    name: 'Bottled Maelstrom',
    text:
        'Have up to 10 more Energy. Your Leader can, once per turn, add 1 '
        'active Energy.',
    isRare: true,
    moreEnergy: 10,
    leader: CardUpgrade(
      id: 'maelstrom',
      name: 'Bottled Maelstrom',
      text:
          '[Activate: Main] [Once Per Turn] Add 1 Energy from your Energy Deck '
          'as active.',
      abilities: [
        CardAbility(
          id: 'voyage_maelstrom',
          trigger: .activateMain,
          oncePerTurn: true,
          effects: [AddEnergyEffect(count: 1, active: true)],
        ),
      ],
    ),
  ),
  Treasure(
    id: 'twin-masts',
    name: 'Twin Masts',
    text: 'Start each fight with 2 more cards.',
    isRare: true,
    extraCards: 2,
  ),
  Treasure(
    id: 'crown',
    name: 'Coral Crown',
    text: 'Your Leader has +1000 power.',
    isRare: true,
    leader: CardUpgrade(
      id: 'crown',
      name: 'Coral Crown',
      text: '+1000 power.',
      power: 1000,
    ),
  ),
  Treasure(
    id: 'heart',
    name: 'Heart of the Sea',
    text: 'Your Leader has +2 Life.',
    isRare: true,
    leader: CardUpgrade(
      id: 'heart',
      name: 'Heart of the Sea',
      text: '+2 Life.',
      life: 2,
    ),
  ),
  Treasure(
    id: 'figurehead',
    name: 'Golden Figurehead',
    text: 'All your Characters have +1000 power.',
    isRare: true,
    cards: CardUpgrade(
      id: 'figurehead',
      name: 'Golden Figurehead',
      text: '+1000 power.',
      power: 1000,
    ),
    matcher: CardMatcher(type: .character),
  ),
  Treasure(
    id: 'black-sail',
    name: 'Black Sail',
    text: 'Characters with a cost of 3 or less have [Rush].',
    isRare: true,
    cards: CardUpgrade(
      id: 'black-sail',
      name: 'Black Sail',
      text: '[Rush]',
      keywords: {.rush},
    ),
    matcher: CardMatcher(type: .character, maxCost: 3),
  ),
  Treasure(
    id: 'tide-clock',
    name: 'Tide Clock',
    text: 'Draw a card at the end of each of your turns.',
    isRare: true,
    leader: CardUpgrade(
      id: 'tide-clock',
      name: 'Tide Clock',
      text: '[End of Your Turn] Draw 1 card.',
      abilities: [
        CardAbility(
          id: 'voyage_tide_clock',
          trigger: .endOfTurn,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
  ),
  Treasure(
    id: 'feather',
    name: 'Albatross Feather',
    text: 'Characters with a cost of 4 or more cost 1 less.',
    isRare: true,
    cards: CardUpgrade(
      id: 'feather',
      name: 'Albatross Feather',
      text: 'Costs 1 less.',
      cost: -1,
    ),
    matcher: CardMatcher(type: .character, minCost: 4),
  ),
];

/// The seas of voyages if a pack does not name them. A map has up to 19 islands.
const List<VoyageSea> defaultSeas = [
  VoyageSea(
    name: 'The Shallows',
    islands: [
      'Gull Rock', 'Lantern Bay', 'Driftwood Cove', 'Saltmarsh', 'Two Palms', //
      'Old Pier', 'Crab Island', 'Weathercock Point', 'Shell Beach', 'Fogbank',
      'Pelican Reef', 'Quiet Harbor', 'Barrel Isle', 'Turtle Back',
      'Whistling Cliffs', 'Net Haven', 'Amber Sands', 'Little Anchor',
      'Seal Point', 'Morning Isle',
    ],
  ),
  VoyageSea(
    name: 'The Long Current',
    islands: [
      'Clockwork Isle', 'Red Orchard', 'Mirror Lagoon', 'Snowcap', //
      'Sunken Gate', 'Cinder Port', 'Whale Graveyard', 'Hanging Gardens',
      'Glass Desert', 'Thunder Steps', 'Mushroom Atoll', 'Masked Town',
      'Copper Falls', 'Bone Bridge', 'Moon Market', 'Kettle Mountain',
      'Spice Harbor', 'The Broken Ring',
      'Lizard Key', 'Paper Town',
    ],
  ),
  VoyageSea(
    name: 'The Storm Belt',
    islands: [
      'Black Maw', 'Ember Throne', 'Storm Eye', "Giants' Rest", //
      'The Last Lighthouse', 'Ashfall', 'Serpent Spine', 'Iron Citadel',
      'Upside-Down Isle', 'Frozen Crown', 'Wailing Strait', 'Dragon Teeth',
      'Lost Meridian', 'Silent Fleet', 'The Drowned City', 'Blood Coral',
      'Skybreak', "World's Edge",
      'The Black Stair', 'Hollow Moon',
    ],
  ),
];

/// Encounters that work with any cards.
const List<VoyageEncounter> defaultEncounters = [
  VoyageEncounter(
    id: 'wreck',
    title: 'A Silent Wreck',
    text:
        'A ship lies on the rocks, with its lamps still burning. Something '
        'moves below deck.',
    choices: [
      EncounterChoice(label: 'Search the hold', lives: -1, treasures: 1),
      EncounterChoice(label: 'Take what floats', gold: 30),
    ],
  ),
  VoyageEncounter(
    id: 'smith',
    title: 'The Floating Smithy',
    text:
        'A smith works on a raft and never looks up. "Leave it here. Pay me. '
        'It will be better."',
    choices: [
      EncounterChoice(label: 'Pay for the good steel', gold: -50, upgrades: 2),
      EncounterChoice(label: 'Ask for a quick fix', upgrades: 1),
    ],
  ),
  VoyageEncounter(
    id: 'stranger',
    title: 'The Stranger at the Rail',
    text:
        'Nobody saw them come aboard. They hold out a card that you have '
        'never seen, and point at your deck.',
    choices: [
      EncounterChoice(label: 'Trade a card', lostCards: 1, customCards: 1),
      EncounterChoice(label: 'Turn away'),
    ],
  ),
  VoyageEncounter(
    id: 'spring',
    title: 'A Warm Spring',
    text: 'The island is not on any chart. The water smells of pine.',
    choices: [
      EncounterChoice(label: 'Rest here', lives: 1),
      EncounterChoice(label: 'Fill the barrels and sell them', gold: 45),
    ],
  ),
  VoyageEncounter(
    id: 'recruits',
    title: 'Three on a Pier',
    text: 'They have packed already. "We heard you are hiring."',
    choices: [
      EncounterChoice(label: 'Take them all', cards: 2),
      EncounterChoice(
        label: 'Take one, and train your crew',
        cards: 1,
        upgrades: 1,
      ),
      EncounterChoice(label: 'Wish them luck'),
    ],
  ),
  VoyageEncounter(
    id: 'fog',
    title: 'Fog Bank',
    text:
        'The crew hears singing. Some want to steer toward it, and some want '
        'to throw cargo overboard and flee.',
    choices: [
      EncounterChoice(label: 'Follow the song', lives: -1, customCards: 2),
      EncounterChoice(label: 'Flee with less cargo', lostCards: 1),
    ],
  ),
  VoyageEncounter(
    id: 'auction',
    title: 'Auction at Midnight',
    text: 'One crate, no questions. The hammer is already in the air.',
    choices: [
      EncounterChoice(label: 'Bid high', gold: -70, treasures: 1),
      EncounterChoice(label: 'Only watch', gold: 10),
    ],
  ),
];

CardDefinition _custom(
  int number,
  String name,
  CardColor color, {
  required int cost,
  required String text,
  int? power,
  int counter = 1000,
  Set<CardKeyword> keywords = const {},
  List<CardAbility> abilities = const [],
}) => CardDefinition(
  id: 'VX01-${number.toString().padLeft(3, '0')}',
  name: name,
  type: power == null ? .event : .character,
  colors: {color},
  cost: cost,
  power: power,
  counter: power == null ? 0 : counter,
  traits: const ['Legend'],
  keywords: keywords,
  effectText: text,
  abilities: abilities,
);

final List<CardDefinition> _customCards = [
  _custom(
    1,
    'Vael, Unbound',
    .red,
    cost: 4,
    power: 8000,
    keywords: const {.rush, .doubleAttack},
    text: '[Rush] [Double Attack]',
  ),
  _custom(
    2,
    'Sky on Fire',
    .red,
    cost: 3,
    text: "[Main] K.O. all of your opponent's Characters with 6000 power or less.",
    abilities: const [
      CardAbility(
        id: 'vx01_002',
        trigger: .onPlay,
        effects: [
          KoAllEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxPower: 6000,
            ),
          ),
        ],
      ),
    ],
  ),
  _custom(
    3,
    'The Walking Reef',
    .green,
    cost: 5,
    power: 10000,
    keywords: const {.blocker, .steadfast},
    text: '[Blocker] [Steadfast]',
  ),
  _custom(
    4,
    'Tidal Command',
    .green,
    cost: 2,
    text:
        "[Main] Rest up to 3 of your opponent's Characters. Set up to 2 of "
        'your Characters as active.',
    abilities: const [
      CardAbility(
        id: 'vx01_004',
        trigger: .onPlay,
        effects: [
          RestTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              mustBeActive: true,
            ),
            maxTargets: 3,
          ),
          SetActiveEffect(
            target: TargetFilter(
              owner: .self,
              zone: .character,
              mustBeRested: true,
            ),
            maxTargets: 2,
          ),
        ],
      ),
    ],
  ),
  _custom(
    5,
    'Archivist of Everything',
    .blue,
    cost: 3,
    power: 5000,
    text: '[On Play] Draw 3 cards.',
    abilities: const [
      CardAbility(
        id: 'vx01_005',
        trigger: .onPlay,
        effects: [DrawCardsEffect(3)],
      ),
    ],
  ),
  _custom(
    6,
    'Maelstrom',
    .blue,
    cost: 3,
    text: "[Main] Return up to 3 of your opponent's Characters to their hand.",
    abilities: const [
      CardAbility(
        id: 'vx01_006',
        trigger: .onPlay,
        effects: [BounceToHandEffect(target: _enemy, maxTargets: 3)],
      ),
    ],
  ),
  _custom(
    7,
    'Engine Heart',
    .purple,
    cost: 2,
    power: 5000,
    text: '[On Play] Add 2 active Energy.',
    abilities: const [
      CardAbility(
        id: 'vx01_007',
        trigger: .onPlay,
        effects: [AddEnergyEffect(count: 2, active: true)],
      ),
    ],
  ),
  _custom(
    8,
    'Colossus of the Forge',
    .purple,
    cost: 7,
    power: 14000,
    keywords: const {.rush, .evasive},
    text: '[Rush] [Evasive] It cannot be blocked.',
  ),
  _custom(
    9,
    'Midnight Recall',
    .black,
    cost: 2,
    text: '[Main] Play a Character with a cost of 6 or less from your trash.',
    abilities: const [
      CardAbility(
        id: 'vx01_009',
        trigger: .onPlay,
        effects: [PlayFromTrashEffect(maxCost: 6)],
      ),
    ],
  ),
  _custom(
    10,
    'The Last Watchman',
    .black,
    cost: 4,
    power: 7000,
    counter: 2000,
    keywords: const {.blocker},
    text: "[Blocker] [On Play] K.O. up to 1 of your opponent's Characters.",
    abilities: const [
      CardAbility(
        id: 'vx01_010',
        trigger: .onPlay,
        effects: [KoTargetEffect(target: _enemy)],
      ),
    ],
  ),
  _custom(
    11,
    'Sunrise Oath',
    .yellow,
    cost: 3,
    text: '[Main] Add 2 cards from the top of your deck to your Life.',
    abilities: const [
      CardAbility(
        id: 'vx01_011',
        trigger: .onPlay,
        effects: [RecoverLifeFromDeckEffect(2)],
      ),
    ],
  ),
  _custom(
    12,
    'Herald of Noon',
    .yellow,
    cost: 5,
    power: 9000,
    keywords: const {.banish},
    text: "[Banish] [On Play] Trash 1 card from your opponent's Life.",
    abilities: const [
      CardAbility(
        id: 'vx01_012',
        trigger: .onPlay,
        effects: [TrashTopLifeEffect(targetOwner: .opponent, count: 1)],
      ),
    ],
  ),
];
