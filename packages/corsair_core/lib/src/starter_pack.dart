import 'ability.dart';
import 'card_catalog.dart';
import 'deck.dart';

/// Pack identifier for the built-in copyright-free 6-color starter set.
const String starterPackId = 'ex01-starter';

/// Semantic version of the built-in starter pack.
const String starterPackVersion = '1.0.0';

/// Builds the 100% original, copyright-free 6-color starter [CardPackManifest].
///
/// Includes 6 Leaders (one per [CardColor]) and 13 distinct non-leader cards
/// per color so every color has a tournament-legal 50-card constructed deck.
CardPackManifest buildStarterPackManifest() => CardPackManifest(
  packId: starterPackId,
  name: 'Corsair Horizons Starter Set',
  version: starterPackVersion,
  cards: [
    ..._buildRedCards(),
    ..._buildGreenCards(),
    ..._buildBlueCards(),
    ..._buildPurpleCards(),
    ..._buildBlackCards(),
    ..._buildYellowCards(),
  ],
);

/// Builds an indexed [CardCatalog] for the built-in starter pack.
CardCatalog buildStarterCatalog() =>
    CardCatalog.fromManifest(buildStarterPackManifest());

/// Builds a tournament-legal 50-card + 1 Leader starter [DeckList] for [color].
DeckList buildStarterDeck(CardColor color) => switch (color) {
  .red => DeckList(
    name: 'Crimson Fleet Starter',
    leaderId: 'EX01-001',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-002', count: 4),
      DeckEntry(cardId: 'EX01-003', count: 4),
      DeckEntry(cardId: 'EX01-004', count: 4),
      DeckEntry(cardId: 'EX01-005', count: 4),
      DeckEntry(cardId: 'EX01-006', count: 4),
      DeckEntry(cardId: 'EX01-007', count: 4),
      DeckEntry(cardId: 'EX01-008', count: 4),
      DeckEntry(cardId: 'EX01-009', count: 4),
      DeckEntry(cardId: 'EX01-010', count: 4),
      DeckEntry(cardId: 'EX01-011', count: 4),
      DeckEntry(cardId: 'EX01-012', count: 4),
      DeckEntry(cardId: 'EX01-013', count: 4),
      DeckEntry(cardId: 'EX01-014', count: 2),
    ],
  ),
  .green => DeckList(
    name: 'Emerald Wardens Starter',
    leaderId: 'EX01-015',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-016', count: 4),
      DeckEntry(cardId: 'EX01-017', count: 4),
      DeckEntry(cardId: 'EX01-018', count: 4),
      DeckEntry(cardId: 'EX01-019', count: 4),
      DeckEntry(cardId: 'EX01-020', count: 4),
      DeckEntry(cardId: 'EX01-021', count: 4),
      DeckEntry(cardId: 'EX01-022', count: 4),
      DeckEntry(cardId: 'EX01-023', count: 4),
      DeckEntry(cardId: 'EX01-024', count: 4),
      DeckEntry(cardId: 'EX01-025', count: 4),
      DeckEntry(cardId: 'EX01-026', count: 4),
      DeckEntry(cardId: 'EX01-027', count: 4),
      DeckEntry(cardId: 'EX01-028', count: 2),
    ],
  ),
  .blue => DeckList(
    name: 'Sapphire Guild Starter',
    leaderId: 'EX01-029',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-030', count: 4),
      DeckEntry(cardId: 'EX01-031', count: 4),
      DeckEntry(cardId: 'EX01-032', count: 4),
      DeckEntry(cardId: 'EX01-033', count: 4),
      DeckEntry(cardId: 'EX01-034', count: 4),
      DeckEntry(cardId: 'EX01-035', count: 4),
      DeckEntry(cardId: 'EX01-036', count: 4),
      DeckEntry(cardId: 'EX01-037', count: 4),
      DeckEntry(cardId: 'EX01-038', count: 4),
      DeckEntry(cardId: 'EX01-039', count: 4),
      DeckEntry(cardId: 'EX01-040', count: 4),
      DeckEntry(cardId: 'EX01-041', count: 4),
      DeckEntry(cardId: 'EX01-042', count: 2),
    ],
  ),
  .purple => DeckList(
    name: 'Amethyst Forge Starter',
    leaderId: 'EX01-043',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-044', count: 4),
      DeckEntry(cardId: 'EX01-045', count: 4),
      DeckEntry(cardId: 'EX01-046', count: 4),
      DeckEntry(cardId: 'EX01-047', count: 4),
      DeckEntry(cardId: 'EX01-048', count: 4),
      DeckEntry(cardId: 'EX01-049', count: 2),
      DeckEntry(cardId: 'EX01-050', count: 4),
      DeckEntry(cardId: 'EX01-051', count: 4),
      DeckEntry(cardId: 'EX01-052', count: 4),
      DeckEntry(cardId: 'EX01-053', count: 4),
      DeckEntry(cardId: 'EX01-054', count: 4),
      DeckEntry(cardId: 'EX01-055', count: 4),
      DeckEntry(cardId: 'EX01-056', count: 4),
    ],
  ),
  .black => DeckList(
    name: 'Obsidian Watch Starter',
    leaderId: 'EX01-057',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-058', count: 4),
      DeckEntry(cardId: 'EX01-059', count: 4),
      DeckEntry(cardId: 'EX01-060', count: 4),
      DeckEntry(cardId: 'EX01-061', count: 4),
      DeckEntry(cardId: 'EX01-062', count: 4),
      DeckEntry(cardId: 'EX01-063', count: 4),
      DeckEntry(cardId: 'EX01-064', count: 4),
      DeckEntry(cardId: 'EX01-065', count: 4),
      DeckEntry(cardId: 'EX01-066', count: 4),
      DeckEntry(cardId: 'EX01-067', count: 4),
      DeckEntry(cardId: 'EX01-068', count: 4),
      DeckEntry(cardId: 'EX01-069', count: 4),
      DeckEntry(cardId: 'EX01-070', count: 2),
    ],
  ),
  .yellow => DeckList(
    name: 'Sunspire Order Starter',
    leaderId: 'EX01-071',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-072', count: 4),
      DeckEntry(cardId: 'EX01-073', count: 4),
      DeckEntry(cardId: 'EX01-074', count: 4),
      DeckEntry(cardId: 'EX01-075', count: 4),
      DeckEntry(cardId: 'EX01-076', count: 2),
      DeckEntry(cardId: 'EX01-077', count: 4),
      DeckEntry(cardId: 'EX01-078', count: 4),
      DeckEntry(cardId: 'EX01-079', count: 4),
      DeckEntry(cardId: 'EX01-080', count: 4),
      DeckEntry(cardId: 'EX01-081', count: 4),
      DeckEntry(cardId: 'EX01-082', count: 4),
      DeckEntry(cardId: 'EX01-083', count: 4),
      DeckEntry(cardId: 'EX01-084', count: 4),
    ],
  ),
};

// -----------------------------------------------------------------------------
// Red — Crimson Fleet (Rush, power buffs, top-deck search, counter pump)
// -----------------------------------------------------------------------------

List<CardDefinition> _buildRedCards() => [
  CardDefinition(
    id: 'EX01-001',
    name: 'Captain Vael, Crimson Vanguard',
    type: .leader,
    colors: const {.red},
    power: 5000,
    life: 5,
    attributes: const {.slash},
    traits: const ['Crimson Fleet', 'Vanguard'],
    effectText: '[Energy x1] [Activate: Main] [Once Per Turn] Give up to 1 of your Leader or Characters +1000 power during this turn.',
    abilities: const [
      CardAbility(
        id: 'ex01_001_main',
        trigger: .activateMain,
        energyRequired: 1,
        oncePerTurn: true,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 1000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-002',
    name: 'Crimson Lookout',
    type: .character,
    colors: const {.red},
    cost: 1,
    power: 2000,
    counter: 1000,
    attributes: const {.ranged},
    traits: const ['Crimson Fleet', 'Scout'],
    effectText: '[On Play] Look at 5 cards from the top of your deck; reveal up to 1 {Crimson Fleet} card and add it to your hand. Place the rest at the bottom of your deck.',
    abilities: const [
      CardAbility(
        id: 'ex01_002_search',
        trigger: .onPlay,
        effects: [
          SearchTopDeckEffect(
            lookCount: 5,
            filter: TargetFilter(
              owner: .self,
              zone: .deckTop,
              requiredTrait: 'Crimson Fleet',
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-003',
    name: 'Ember Quartermaster',
    type: .character,
    colors: const {.red},
    cost: 2,
    power: 3000,
    counter: 2000,
    attributes: const {.wisdom},
    traits: const ['Crimson Fleet', 'Crew'],
  ),
  CardDefinition(
    id: 'EX01-004',
    name: 'Cinder Skirmisher',
    type: .character,
    colors: const {.red},
    cost: 2,
    power: 3000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Crimson Fleet', 'Vanguard'],
    effectText: '[On Play] Give up to 1 of your Leader or Characters +2000 power during this turn.',
    abilities: const [
      CardAbility(
        id: 'ex01_004_buff',
        trigger: .onPlay,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-005',
    name: 'Scarlet Striker',
    type: .character,
    colors: const {.red},
    cost: 3,
    power: 4000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Crimson Fleet', 'Raider'],
    keywords: const {.rush},
    effectText:
        '[Rush] (This card can attack on the turn in which it is played.)',
  ),
  CardDefinition(
    id: 'EX01-006',
    name: 'Blazing Privateer',
    type: .character,
    colors: const {.red},
    cost: 5,
    power: 6000,
    attributes: const {.strike},
    traits: const ['Crimson Fleet', 'Raider'],
    keywords: const {.rush},
    effectText:
        '[Rush] (This card can attack on the turn in which it is played.)',
  ),
  CardDefinition(
    id: 'EX01-007',
    name: 'Flare Volley',
    type: .event,
    colors: const {.red},
    cost: 1,
    traits: const ['Crimson Fleet'],
    effectText: '[Main] Give up to 1 of your Leader or Characters +2000 power during this turn. [Counter] Give up to 1 of your Leader or Characters +3000 power during this battle.',
    abilities: const [
      CardAbility(
        id: 'ex01_007_main',
        trigger: .onPlay,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
      CardAbility(
        id: 'ex01_007_counter',
        trigger: .counter,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 3000,
            duration: .thisBattle,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-008',
    name: 'Crimson Cannonade',
    type: .event,
    colors: const {.red},
    cost: 2,
    traits: const ['Crimson Fleet'],
    effectText: "[Main] K.O. up to 1 of your opponent's Characters with 4000 power or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_008_ko',
        trigger: .onPlay,
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxPower: 4000,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-009',
    name: 'Deckhand Recruit',
    type: .character,
    colors: const {.red},
    cost: 1,
    power: 3000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Crimson Fleet', 'Crew'],
  ),
  CardDefinition(
    id: 'EX01-010',
    name: 'Shielded Cutlass',
    type: .character,
    colors: const {.red},
    cost: 2,
    power: 2000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Crimson Fleet', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-011',
    name: 'Redwave Duelist',
    type: .character,
    colors: const {.red},
    cost: 3,
    power: 5000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Crimson Fleet', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-012',
    name: 'Hearthfire Gunner',
    type: .character,
    colors: const {.red},
    cost: 4,
    power: 6000,
    counter: 1000,
    attributes: const {.ranged},
    traits: const ['Crimson Fleet', 'Crew'],
  ),
  CardDefinition(
    id: 'EX01-013',
    name: 'Redoubt Lancer',
    type: .character,
    colors: const {.red},
    cost: 4,
    power: 5000,
    counter: 2000,
    attributes: const {.slash},
    traits: const ['Crimson Fleet', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-014',
    name: 'Admiral Ignis',
    type: .character,
    colors: const {.red},
    cost: 7,
    power: 8000,
    attributes: const {.special},
    traits: const ['Crimson Fleet', 'Commander'],
    effectText: "[On Play] Give up to 1 of your opponent's Characters -3000 power during this turn.",
    abilities: const [
      CardAbility(
        id: 'ex01_014_debuff',
        trigger: .onPlay,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .opponent, zone: .character),
            delta: -3000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
];

// -----------------------------------------------------------------------------
// Green — Emerald Wardens (Blockers, resting, restanding, Stage)
// -----------------------------------------------------------------------------

List<CardDefinition> _buildGreenCards() => [
  CardDefinition(
    id: 'EX01-015',
    name: 'Captain Lyra, Emerald Warden',
    type: .leader,
    colors: const {.green},
    power: 5000,
    life: 5,
    attributes: const {.ranged},
    traits: const ['Emerald Wardens', 'Navigator'],
    effectText: "[Activate: Main] [Once Per Turn] (2) (You may rest 2 Energy): Rest up to 1 of your opponent's Characters with a cost of 4 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_015_rest',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestEnergyCost(2)],
        effects: [
          RestTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 4,
              mustBeActive: true,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-016',
    name: 'Canopy Sentinel',
    type: .character,
    colors: const {.green},
    cost: 2,
    power: 2000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Emerald Wardens', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-017',
    name: 'Briar Snarer',
    type: .character,
    colors: const {.green},
    cost: 3,
    power: 4000,
    counter: 1000,
    attributes: const {.special},
    traits: const ['Emerald Wardens', 'Ranger'],
    effectText: "[On Play] Rest up to 1 of your opponent's Characters with a cost of 4 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_017_rest',
        trigger: .onPlay,
        effects: [
          RestTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 4,
              mustBeActive: true,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-018',
    name: 'Windborne Duelist',
    type: .character,
    colors: const {.green},
    cost: 5,
    power: 6000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Emerald Wardens', 'Vanguard'],
    effectText: '[Activate: Main] [Once Per Turn] (2): Set up to 1 of your rested Characters with a cost of 5 or less as active.',
    abilities: const [
      CardAbility(
        id: 'ex01_018_restand',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestEnergyCost(2)],
        effects: [
          SetActiveEffect(
            target: TargetFilter(
              owner: .self,
              zone: .character,
              maxCost: 5,
              mustBeRested: true,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-019',
    name: 'Gale Bind',
    type: .event,
    colors: const {.green},
    cost: 2,
    traits: const ['Emerald Wardens'],
    effectText: "[Main] Rest up to 1 of your opponent's Characters with a cost of 5 or less. [Counter] Give up to 1 of your Leader or Characters +3000 power during this battle.",
    abilities: const [
      CardAbility(
        id: 'ex01_019_main',
        trigger: .onPlay,
        effects: [
          RestTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 5,
              mustBeActive: true,
            ),
          ),
        ],
      ),
      CardAbility(
        id: 'ex01_019_counter',
        trigger: .counter,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 3000,
            duration: .thisBattle,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-020',
    name: 'Emerald Drydock',
    type: .stage,
    colors: const {.green},
    cost: 2,
    traits: const ['Emerald Wardens'],
    effectText: '[Activate: Main] [Once Per Turn] You may rest this Stage: Give up to 1 of your Leader or Characters +1000 power during this turn.',
    abilities: const [
      CardAbility(
        id: 'ex01_020_stage',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestSelfCost()],
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 1000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-021',
    name: 'Verdant Pathfinder',
    type: .character,
    colors: const {.green},
    cost: 1,
    power: 2000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Emerald Wardens', 'Navigator'],
    effectText: '[On Play] Look at 5 cards from the top of your deck; reveal up to 1 {Emerald Wardens} card and add it to your hand. Place the rest at the bottom of your deck.',
    abilities: const [
      CardAbility(
        id: 'ex01_021_search',
        trigger: .onPlay,
        effects: [
          SearchTopDeckEffect(
            lookCount: 5,
            filter: TargetFilter(
              owner: .self,
              zone: .deckTop,
              requiredTrait: 'Emerald Wardens',
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-022',
    name: 'Bramble Guard',
    type: .character,
    colors: const {.green},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Emerald Wardens', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-023',
    name: 'Mosscloak Scout',
    type: .character,
    colors: const {.green},
    cost: 1,
    power: 3000,
    counter: 1000,
    attributes: const {.ranged},
    traits: const ['Emerald Wardens', 'Scout'],
  ),
  CardDefinition(
    id: 'EX01-024',
    name: 'Timber Helmsman',
    type: .character,
    colors: const {.green},
    cost: 2,
    power: 3000,
    counter: 2000,
    attributes: const {.wisdom},
    traits: const ['Emerald Wardens', 'Navigator'],
  ),
  CardDefinition(
    id: 'EX01-025',
    name: 'Jade Harpooner',
    type: .character,
    colors: const {.green},
    cost: 3,
    power: 5000,
    counter: 1000,
    attributes: const {.ranged},
    traits: const ['Emerald Wardens', 'Ranger'],
  ),
  CardDefinition(
    id: 'EX01-026',
    name: 'Sylvan Corsair',
    type: .character,
    colors: const {.green},
    cost: 4,
    power: 6000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Emerald Wardens', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-027',
    name: 'Thornwall Ranger',
    type: .character,
    colors: const {.green},
    cost: 5,
    power: 7000,
    counter: 1000,
    attributes: const {.ranged},
    traits: const ['Emerald Wardens', 'Ranger'],
  ),
  CardDefinition(
    id: 'EX01-028',
    name: 'Sovereign Oakheart',
    type: .character,
    colors: const {.green},
    cost: 8,
    power: 8000,
    attributes: const {.strike},
    traits: const ['Emerald Wardens', 'Commander'],
    keywords: const {.blocker},
    effectText:
        '[Blocker] [On Play] Set up to 1 of your rested Characters as active.',
    abilities: const [
      CardAbility(
        id: 'ex01_028_restand',
        trigger: .onPlay,
        effects: [
          SetActiveEffect(
            target: TargetFilter(
              owner: .self,
              zone: .character,
              mustBeRested: true,
            ),
          ),
        ],
      ),
    ],
  ),
];

// -----------------------------------------------------------------------------
// Blue — Sapphire Guild (Bounce, bottom-deck, card draw, Blockers)
// -----------------------------------------------------------------------------

List<CardDefinition> _buildBlueCards() => [
  CardDefinition(
    id: 'EX01-029',
    name: 'Magistrate Corin, Tide Tactician',
    type: .leader,
    colors: const {.blue},
    power: 5000,
    life: 5,
    attributes: const {.wisdom},
    traits: const ['Sapphire Guild', 'Tactician'],
    effectText: '[Energy x1] [When Attacking] Draw 1 card.',
    abilities: const [
      CardAbility(
        id: 'ex01_029_draw',
        trigger: .whenAttacking,
        energyRequired: 1,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-030',
    name: 'Tidecaller Clerk',
    type: .character,
    colors: const {.blue},
    cost: 2,
    power: 3000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Sapphire Guild', 'Scholar'],
    effectText: '[On Play] Draw 1 card.',
    abilities: const [
      CardAbility(
        id: 'ex01_030_draw',
        trigger: .onPlay,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-031',
    name: 'Riptide Envoy',
    type: .character,
    colors: const {.blue},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.special},
    traits: const ['Sapphire Guild', 'Tactician'],
    effectText: "[On Play] Return up to 1 of your opponent's Characters with a cost of 4 or less to its owner's hand.",
    abilities: const [
      CardAbility(
        id: 'ex01_031_bounce',
        trigger: .onPlay,
        effects: [
          BounceToHandEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 4,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-032',
    name: 'Abyssal Undertow',
    type: .event,
    colors: const {.blue},
    cost: 4,
    traits: const ['Sapphire Guild'],
    effectText: "[Main] Place up to 1 of your opponent's Characters with a cost of 6 or less at the bottom of its owner's deck.",
    abilities: const [
      CardAbility(
        id: 'ex01_032_bottom',
        trigger: .onPlay,
        effects: [
          BottomDeckEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 6,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-033',
    name: 'Coral Bastion',
    type: .character,
    colors: const {.blue},
    cost: 3,
    power: 4000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Sapphire Guild', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-034',
    name: 'Azure Chartmaker',
    type: .character,
    colors: const {.blue},
    cost: 1,
    power: 2000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Sapphire Guild', 'Scholar'],
    effectText: '[On Play] Look at 5 cards from the top of your deck; reveal up to 1 {Sapphire Guild} card and add it to your hand. Place the rest at the bottom of your deck.',
    abilities: const [
      CardAbility(
        id: 'ex01_034_search',
        trigger: .onPlay,
        effects: [
          SearchTopDeckEffect(
            lookCount: 5,
            filter: TargetFilter(
              owner: .self,
              zone: .deckTop,
              requiredTrait: 'Sapphire Guild',
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-035',
    name: 'Spindrift Ward',
    type: .event,
    colors: const {.blue},
    cost: 1,
    traits: const ['Sapphire Guild'],
    effectText: '[Counter] Give up to 1 of your Leader or Characters +3000 power during this battle.',
    abilities: const [
      CardAbility(
        id: 'ex01_035_counter',
        trigger: .counter,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 3000,
            duration: .thisBattle,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-036',
    name: 'Archivist Mariner',
    type: .character,
    colors: const {.blue},
    cost: 5,
    power: 6000,
    attributes: const {.wisdom},
    traits: const ['Sapphire Guild', 'Scholar'],
    effectText: '[On Play] Draw 2 cards.',
    abilities: const [
      CardAbility(
        id: 'ex01_036_draw',
        trigger: .onPlay,
        effects: [DrawCardsEffect(2)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-037',
    name: 'Harbor Scribe',
    type: .character,
    colors: const {.blue},
    cost: 1,
    power: 3000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Sapphire Guild', 'Scholar'],
  ),
  CardDefinition(
    id: 'EX01-038',
    name: 'Compass Tinker',
    type: .character,
    colors: const {.blue},
    cost: 2,
    power: 3000,
    counter: 2000,
    attributes: const {.wisdom},
    traits: const ['Sapphire Guild', 'Crew'],
  ),
  CardDefinition(
    id: 'EX01-039',
    name: 'Cobalt Musketeer',
    type: .character,
    colors: const {.blue},
    cost: 3,
    power: 5000,
    counter: 1000,
    attributes: const {.ranged},
    traits: const ['Sapphire Guild', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-040',
    name: 'Galleon Tactician',
    type: .character,
    colors: const {.blue},
    cost: 4,
    power: 6000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Sapphire Guild', 'Tactician'],
  ),
  CardDefinition(
    id: 'EX01-041',
    name: 'Bluefin Pikeman',
    type: .character,
    colors: const {.blue},
    cost: 5,
    power: 7000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Sapphire Guild', 'Guard'],
  ),
  CardDefinition(
    id: 'EX01-042',
    name: 'Grand Admiral Celene',
    type: .character,
    colors: const {.blue},
    cost: 7,
    power: 8000,
    attributes: const {.special},
    traits: const ['Sapphire Guild', 'Commander'],
    effectText: "[On Play] Place up to 1 of your opponent's Characters with a cost of 5 or less at the bottom of its owner's deck.",
    abilities: const [
      CardAbility(
        id: 'ex01_042_bottom',
        trigger: .onPlay,
        effects: [
          BottomDeckEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 5,
            ),
          ),
        ],
      ),
    ],
  ),
];

// -----------------------------------------------------------------------------
// Purple — Amethyst Forge (Energy ramp, Return-Energy payoffs, Blockers, Boss)
// -----------------------------------------------------------------------------

List<CardDefinition> _buildPurpleCards() => [
  CardDefinition(
    id: 'EX01-043',
    name: 'Forgemaster Orin, Aether Baron',
    type: .leader,
    colors: const {.purple},
    power: 5000,
    life: 5,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Artificer'],
    effectText: '[Activate: Main] [Once Per Turn] Energy -1: Give up to 1 of your Leader or Characters +2000 power during this turn.',
    abilities: const [
      CardAbility(
        id: 'ex01_043_main',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [ReturnEnergyCost(1)],
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-044',
    name: 'Aether Stoker',
    type: .character,
    colors: const {.purple},
    cost: 3,
    power: 4000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Artificer'],
    effectText:
        '[On Play] Add up to 1 Energy card from your Energy deck and rest it.',
    abilities: const [
      CardAbility(
        id: 'ex01_044_ramp',
        trigger: .onPlay,
        effects: [AddEnergyEffect(count: 1, active: false, upTo: true)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-045',
    name: 'Crucible Engineer',
    type: .character,
    colors: const {.purple},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Amethyst Forge', 'Artificer'],
    effectText: '[On Play] Add up to 1 Energy card from your Energy deck and set it as active.',
    abilities: const [
      CardAbility(
        id: 'ex01_045_ramp',
        trigger: .onPlay,
        effects: [AddEnergyEffect(count: 1, active: true, upTo: true)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-046',
    name: 'Voidbreaker Brute',
    type: .character,
    colors: const {.purple},
    cost: 5,
    power: 6000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Juggernaut'],
    effectText: "[On Play] Energy -1: K.O. up to 1 of your opponent's Characters with a cost of 4 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_046_ko',
        trigger: .onPlay,
        costs: [ReturnEnergyCost(1)],
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 4,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-047',
    name: 'Amethyst Sentinel',
    type: .character,
    colors: const {.purple},
    cost: 3,
    power: 4000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-048',
    name: 'Rift Surge',
    type: .event,
    colors: const {.purple},
    cost: 2,
    traits: const ['Amethyst Forge'],
    effectText: '[Main] Energy -1: Give up to 1 of your Leader or Characters +4000 power during this turn. [Counter] Give up to 1 of your Leader or Characters +3000 power during this battle.',
    abilities: const [
      CardAbility(
        id: 'ex01_048_main',
        trigger: .onPlay,
        costs: [ReturnEnergyCost(1)],
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 4000,
            duration: .thisTurn,
          ),
        ],
      ),
      CardAbility(
        id: 'ex01_048_counter',
        trigger: .counter,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 3000,
            duration: .thisBattle,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-049',
    name: 'Dreadnought Titan',
    type: .character,
    colors: const {.purple},
    cost: 7,
    power: 8000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Juggernaut'],
    keywords: const {.rush, .doubleAttack},
    effectText: "[Rush] [Double Attack] (This card deals 2 damage to the opponent's Leader.)",
  ),
  CardDefinition(
    id: 'EX01-050',
    name: 'Foundry Apprentice',
    type: .character,
    colors: const {.purple},
    cost: 1,
    power: 2000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Amethyst Forge', 'Artificer'],
    effectText: '[On Play] Look at 5 cards from the top of your deck; reveal up to 1 {Amethyst Forge} card and add it to your hand. Place the rest at the bottom of your deck.',
    abilities: const [
      CardAbility(
        id: 'ex01_050_search',
        trigger: .onPlay,
        effects: [
          SearchTopDeckEffect(
            lookCount: 5,
            filter: TargetFilter(
              owner: .self,
              zone: .deckTop,
              requiredTrait: 'Amethyst Forge',
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-051',
    name: 'Slag Deckhand',
    type: .character,
    colors: const {.purple},
    cost: 1,
    power: 3000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Crew'],
  ),
  CardDefinition(
    id: 'EX01-052',
    name: 'Valve Mechanic',
    type: .character,
    colors: const {.purple},
    cost: 2,
    power: 3000,
    counter: 2000,
    attributes: const {.wisdom},
    traits: const ['Amethyst Forge', 'Artificer'],
  ),
  CardDefinition(
    id: 'EX01-053',
    name: 'Violet Enforcer',
    type: .character,
    colors: const {.purple},
    cost: 3,
    power: 5000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-054',
    name: 'Steamhammer Raider',
    type: .character,
    colors: const {.purple},
    cost: 4,
    power: 6000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Juggernaut'],
  ),
  CardDefinition(
    id: 'EX01-055',
    name: 'Plummeting Colossus',
    type: .character,
    colors: const {.purple},
    cost: 6,
    power: 7000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Juggernaut'],
    effectText: '[When Attacking] Energy -1: Give up to 1 of your Leader or Characters +2000 power during this turn.',
    abilities: const [
      CardAbility(
        id: 'ex01_055_attack',
        trigger: .whenAttacking,
        costs: [ReturnEnergyCost(1)],
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-056',
    name: 'Ironclad Gatekeeper',
    type: .character,
    colors: const {.purple},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Amethyst Forge', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
];

// -----------------------------------------------------------------------------
// Black — Obsidian Watch (Cost reduction, cost-based K.O., Blockers, Banish)
// -----------------------------------------------------------------------------

List<CardDefinition> _buildBlackCards() => [
  CardDefinition(
    id: 'EX01-057',
    name: 'Warden Kael, Obsidian Arbiter',
    type: .leader,
    colors: const {.black},
    power: 5000,
    life: 5,
    attributes: const {.slash},
    traits: const ['Obsidian Watch', 'Warden'],
    effectText: "[Activate: Main] [Once Per Turn] (1): Give up to 1 of your opponent's Characters -2 cost during this turn.",
    abilities: const [
      CardAbility(
        id: 'ex01_057_cost',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestEnergyCost(1)],
        effects: [
          ModifyCostEffect(
            target: TargetFilter(owner: .opponent, zone: .character),
            delta: -2,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-058',
    name: 'Ashveil Sapper',
    type: .character,
    colors: const {.black},
    cost: 2,
    power: 3000,
    counter: 1000,
    attributes: const {.special},
    traits: const ['Obsidian Watch', 'Warden'],
    effectText: "[On Play] Give up to 1 of your opponent's Characters -2 cost during this turn.",
    abilities: const [
      CardAbility(
        id: 'ex01_058_cost',
        trigger: .onPlay,
        effects: [
          ModifyCostEffect(
            target: TargetFilter(owner: .opponent, zone: .character),
            delta: -2,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-059',
    name: 'Gloom Inquisitor',
    type: .character,
    colors: const {.black},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Obsidian Watch', 'Executioner'],
    effectText: "[On Play] K.O. up to 1 of your opponent's Characters with a cost of 3 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_059_ko',
        trigger: .onPlay,
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 3,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-060',
    name: 'Ebon Warder',
    type: .character,
    colors: const {.black},
    cost: 2,
    power: 2000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Obsidian Watch', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-061',
    name: 'Dusk Reaver',
    type: .character,
    colors: const {.black},
    cost: 5,
    power: 6000,
    attributes: const {.slash},
    traits: const ['Obsidian Watch', 'Executioner'],
    keywords: const {.banish},
    effectText: '[Banish] (When this card deals damage, the target card is trashed without activating its Trigger.)',
  ),
  CardDefinition(
    id: 'EX01-062',
    name: 'Sentence of Iron',
    type: .event,
    colors: const {.black},
    cost: 3,
    traits: const ['Obsidian Watch'],
    effectText: "[Main] K.O. up to 1 of your opponent's Characters with a cost of 4 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_062_ko',
        trigger: .onPlay,
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 4,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-063',
    name: 'Shadow Bailiff',
    type: .character,
    colors: const {.black},
    cost: 3,
    power: 4000,
    counter: 2000,
    attributes: const {.wisdom},
    traits: const ['Obsidian Watch', 'Warden'],
    effectText: "[On Play] Give up to 1 of your opponent's Characters -3 cost during this turn.",
    abilities: const [
      CardAbility(
        id: 'ex01_063_cost',
        trigger: .onPlay,
        effects: [
          ModifyCostEffect(
            target: TargetFilter(owner: .opponent, zone: .character),
            delta: -3,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-064',
    name: 'Nightwatch Sentry',
    type: .character,
    colors: const {.black},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Obsidian Watch', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-065',
    name: 'Cinderwatch Informant',
    type: .character,
    colors: const {.black},
    cost: 1,
    power: 2000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Obsidian Watch', 'Scout'],
    effectText: '[On Play] Look at 5 cards from the top of your deck; reveal up to 1 {Obsidian Watch} card and add it to your hand. Place the rest at the bottom of your deck.',
    abilities: const [
      CardAbility(
        id: 'ex01_065_search',
        trigger: .onPlay,
        effects: [
          SearchTopDeckEffect(
            lookCount: 5,
            filter: TargetFilter(
              owner: .self,
              zone: .deckTop,
              requiredTrait: 'Obsidian Watch',
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-066',
    name: 'Slate Watchman',
    type: .character,
    colors: const {.black},
    cost: 1,
    power: 3000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Obsidian Watch', 'Guard'],
  ),
  CardDefinition(
    id: 'EX01-067',
    name: 'Onyx Halberdier',
    type: .character,
    colors: const {.black},
    cost: 3,
    power: 5000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Obsidian Watch', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-068',
    name: 'Bastion Executioner',
    type: .character,
    colors: const {.black},
    cost: 4,
    power: 6000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Obsidian Watch', 'Executioner'],
  ),
  CardDefinition(
    id: 'EX01-069',
    name: 'Dread Captain Morne',
    type: .character,
    colors: const {.black},
    cost: 6,
    power: 7000,
    attributes: const {.slash},
    traits: const ['Obsidian Watch', 'Commander'],
    keywords: const {.banish},
    effectText: "[Banish] [On Play] Give up to 1 of your opponent's Characters -4 cost during this turn.",
    abilities: const [
      CardAbility(
        id: 'ex01_069_cost',
        trigger: .onPlay,
        effects: [
          ModifyCostEffect(
            target: TargetFilter(owner: .opponent, zone: .character),
            delta: -4,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-070',
    name: 'Warden of the Abyss',
    type: .character,
    colors: const {.black},
    cost: 8,
    power: 8000,
    attributes: const {.special},
    traits: const ['Obsidian Watch', 'Commander'],
    effectText: "[On Play] K.O. up to 1 of your opponent's Characters with a cost of 5 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_070_ko',
        trigger: .onPlay,
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 5,
            ),
          ),
        ],
      ),
    ],
  ),
];

// -----------------------------------------------------------------------------
// Yellow — Sunspire Order (Life Triggers, Life recovery/trash, Double Attack)
// -----------------------------------------------------------------------------

List<CardDefinition> _buildYellowCards() => [
  CardDefinition(
    id: 'EX01-071',
    name: 'Oracle Solis, Sunspire Seer',
    type: .leader,
    colors: const {.yellow},
    power: 5000,
    life: 5,
    attributes: const {.special},
    traits: const ['Sunspire Order', 'Oracle'],
    effectText: '[Activate: Main] [Once Per Turn] (1), add 1 card from the top of your Life to your hand: Give up to 1 of your Leader or Characters +2000 power during this turn.',
    abilities: const [
      CardAbility(
        id: 'ex01_071_main',
        trigger: .activateMain,
        oncePerTurn: true,
        costs: [RestEnergyCost(1), TakeLifeCost(1)],
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 2000,
            duration: .thisTurn,
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-072',
    name: 'Dawn Acolyte',
    type: .character,
    colors: const {.yellow},
    cost: 2,
    power: 3000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Sunspire Order', 'Oracle'],
    triggerText: '[Trigger] Draw 2 cards.',
    abilities: const [
      CardAbility(
        id: 'ex01_072_trigger',
        trigger: .lifeTrigger,
        effects: [DrawCardsEffect(2)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-073',
    name: 'Solar Bolt',
    type: .event,
    colors: const {.yellow},
    cost: 2,
    traits: const ['Sunspire Order'],
    effectText: "[Main] K.O. up to 1 of your opponent's Characters with a cost of 3 or less.",
    triggerText: "[Trigger] K.O. up to 1 of your opponent's Characters with a cost of 4 or less.",
    abilities: const [
      CardAbility(
        id: 'ex01_073_main',
        trigger: .onPlay,
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 3,
            ),
          ),
        ],
      ),
      CardAbility(
        id: 'ex01_073_trigger',
        trigger: .lifeTrigger,
        effects: [
          KoTargetEffect(
            target: TargetFilter(
              owner: .opponent,
              zone: .character,
              maxCost: 4,
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-074',
    name: 'Sanctuary Mender',
    type: .character,
    colors: const {.yellow},
    cost: 5,
    power: 6000,
    attributes: const {.special},
    traits: const ['Sunspire Order', 'Oracle'],
    effectText: '[On Play] Add 1 card from the top of your deck to the top of your Life cards.',
    abilities: const [
      CardAbility(
        id: 'ex01_074_recover',
        trigger: .onPlay,
        effects: [RecoverLifeFromDeckEffect(1)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-075',
    name: 'Sunburst Zealot',
    type: .character,
    colors: const {.yellow},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.special},
    traits: const ['Sunspire Order', 'Seraph'],
    effectText: "[On Play] Trash 1 card from the top of your opponent's Life.",
    abilities: const [
      CardAbility(
        id: 'ex01_075_burn',
        trigger: .onPlay,
        effects: [TrashTopLifeEffect(targetOwner: .opponent, count: 1)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-076',
    name: 'Aurelia, Dawn Sovereign',
    type: .character,
    colors: const {.yellow},
    cost: 8,
    power: 9000,
    attributes: const {.special},
    traits: const ['Sunspire Order', 'Seraph'],
    keywords: const {.doubleAttack},
    effectText: "[Double Attack] [On Play] Trash 1 card from the top of your opponent's Life.",
    abilities: const [
      CardAbility(
        id: 'ex01_076_burn',
        trigger: .onPlay,
        effects: [TrashTopLifeEffect(targetOwner: .opponent, count: 1)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-077',
    name: 'Gilded Shieldbearer',
    type: .character,
    colors: const {.yellow},
    cost: 3,
    power: 4000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Sunspire Order', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
    triggerText: '[Trigger] Add 1 card from the top of your deck to the top of your Life cards.',
    abilities: const [
      CardAbility(
        id: 'ex01_077_trigger',
        trigger: .lifeTrigger,
        effects: [RecoverLifeFromDeckEffect(1)],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-078',
    name: 'Radiant Herald',
    type: .character,
    colors: const {.yellow},
    cost: 1,
    power: 2000,
    counter: 1000,
    attributes: const {.wisdom},
    traits: const ['Sunspire Order', 'Oracle'],
    effectText: '[On Play] Look at 5 cards from the top of your deck; reveal up to 1 {Sunspire Order} card and add it to your hand. Place the rest at the bottom of your deck.',
    abilities: const [
      CardAbility(
        id: 'ex01_078_search',
        trigger: .onPlay,
        effects: [
          SearchTopDeckEffect(
            lookCount: 5,
            filter: TargetFilter(
              owner: .self,
              zone: .deckTop,
              requiredTrait: 'Sunspire Order',
            ),
          ),
        ],
      ),
    ],
  ),
  CardDefinition(
    id: 'EX01-079',
    name: 'Sunlit Initiate',
    type: .character,
    colors: const {.yellow},
    cost: 1,
    power: 3000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Sunspire Order', 'Crew'],
  ),
  CardDefinition(
    id: 'EX01-080',
    name: 'Amber Choirist',
    type: .character,
    colors: const {.yellow},
    cost: 2,
    power: 3000,
    counter: 2000,
    attributes: const {.wisdom},
    traits: const ['Sunspire Order', 'Oracle'],
  ),
  CardDefinition(
    id: 'EX01-081',
    name: 'Beacon Lancer',
    type: .character,
    colors: const {.yellow},
    cost: 3,
    power: 5000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Sunspire Order', 'Vanguard'],
  ),
  CardDefinition(
    id: 'EX01-082',
    name: 'Solstice Templar',
    type: .character,
    colors: const {.yellow},
    cost: 4,
    power: 6000,
    counter: 1000,
    attributes: const {.slash},
    traits: const ['Sunspire Order', 'Seraph'],
  ),
  CardDefinition(
    id: 'EX01-083',
    name: 'Golden Bastion',
    type: .character,
    colors: const {.yellow},
    cost: 4,
    power: 5000,
    counter: 1000,
    attributes: const {.strike},
    traits: const ['Sunspire Order', 'Guard'],
    keywords: const {.blocker},
    effectText: '[Blocker] (After your opponent declares an attack, you may rest this card to make it the new target of the attack.)',
  ),
  CardDefinition(
    id: 'EX01-084',
    name: 'Radiant Ward',
    type: .event,
    colors: const {.yellow},
    cost: 1,
    traits: const ['Sunspire Order'],
    effectText: '[Counter] Give up to 1 of your Leader or Characters +3000 power during this battle.',
    triggerText: '[Trigger] Draw 1 card.',
    abilities: const [
      CardAbility(
        id: 'ex01_084_counter',
        trigger: .counter,
        effects: [
          ModifyPowerEffect(
            target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
            delta: 3000,
            duration: .thisBattle,
          ),
        ],
      ),
      CardAbility(
        id: 'ex01_084_trigger',
        trigger: .lifeTrigger,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  ),
];
