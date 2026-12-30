//! `GameRules` of `game_rules.dart`: the numbers of a game, and its turn and
//! attack as graphs of phases. Dart has checked the file, so this only reads.

use crate::ability::{conditions_from, Condition};
use crate::filter::AbilityTrigger;
use crate::json::*;
use crate::named;
use crate::steps::EmptyDeck;

/// The phase that ends a turn or an attack.
pub const FINISH_PHASE: &str = "finish";

named!(RulesStepKind {
    ReadyCards = "readyCards",
    ReturnEnergy = "returnEnergy",
    Draw = "draw",
    GainEnergy = "gainEnergy",
    DiscardDownTo = "discardDownTo",
    Trigger = "trigger",
    DealDamage = "dealDamage",
});
named!(RulesAction { Play = "play", Attach = "attach", Activate = "activate", Attack = "attack", Block = "block", Counter = "counter" });
named!(LifeLoss { NextHit = "nextHit", AtZero = "atZero" });
named!(FullBoard { Replace = "replace", Refuse = "refuse" });
named!(AttackTarget { Leader = "leader", RestedCharacters = "restedCharacters", ActiveCharacters = "activeCharacters" });

#[derive(Clone, Debug)]
pub struct RulesStep {
    pub kind: RulesStepKind,
    pub count: i64,
    pub trigger: Option<AbilityTrigger>,
    pub when: Vec<Condition>,
}

#[derive(Clone, Debug)]
pub struct PhaseExit {
    pub to: String,
    pub when: Vec<Condition>,
}

#[derive(Clone, Debug)]
pub struct RulesPhase {
    pub id: String,
    pub name: String,
    pub exits: Vec<PhaseExit>,
    pub auto: Vec<RulesStep>,
    pub actions: Vec<RulesAction>,
}

/// The phases in the order of the file.
#[derive(Clone, Debug)]
pub struct PhaseGraph {
    pub start: String,
    pub phases: Vec<RulesPhase>,
}

impl PhaseGraph {
    fn from_json(json: &Obj) -> PhaseGraph {
        let phases = obj(&json["phases"])
            .iter()
            .map(|(id, raw)| {
                let phase = obj(raw);
                let exits = match &phase["next"] {
                    J::String(to) => vec![PhaseExit { to: to.clone(), when: Vec::new() }],
                    J::Array(list) => list
                        .iter()
                        .map(|exit| PhaseExit { to: req_str(obj(exit), "to").to_string(), when: conditions_from(obj(exit), "when") })
                        .collect(),
                    other => panic!("unknown exits of a phase: {other}"),
                };
                RulesPhase {
                    id: id.clone(),
                    name: opt_str(phase, "name").unwrap_or(id).to_string(),
                    exits,
                    auto: opt_list(phase, "auto")
                        .iter()
                        .map(|raw| {
                            let step = obj(raw);
                            RulesStep {
                                kind: RulesStepKind::from_name(req_str(step, "do")),
                                count: opt_int(step, "count").unwrap_or(1),
                                trigger: AbilityTrigger::opt(step, "trigger"),
                                when: conditions_from(step, "when"),
                            }
                        })
                        .collect(),
                    actions: str_list(phase, "actions").map(RulesAction::from_name).collect(),
                }
            })
            .collect();
        PhaseGraph { start: req_str(json, "start").to_string(), phases }
    }

    pub fn phase(&self, id: &str) -> Option<&RulesPhase> {
        self.phases.iter().find(|phase| phase.id == id)
    }

    /// Whether no phase after `phase` lets a player act.
    pub fn is_last_to_act(&self, phase: &RulesPhase) -> bool {
        let mut seen: Vec<&str> = Vec::new();
        let mut open: Vec<&str> = phase.exits.iter().map(|exit| exit.to.as_str()).collect();
        while let Some(id) = open.pop() {
            let Some(next) = self.phase(id) else { continue };
            if seen.contains(&next.id.as_str()) {
                continue;
            }
            seen.push(&next.id);
            if !next.actions.is_empty() {
                return false;
            }
            open.extend(next.exits.iter().map(|exit| exit.to.as_str()));
        }
        true
    }
}

#[derive(Clone, Debug)]
pub struct GameRules {
    pub id: String,
    pub name: String,
    pub min_deck_size: i64,
    pub max_deck_size: i64,
    pub copies: i64,
    pub leader_colors: bool,
    pub opening_hand: i64,
    pub extra_cards_for_second: i64,
    pub can_mulligan: bool,
    pub chooses_turn_order: bool,
    pub max_energy: i64,
    pub attached_power: i64,
    pub attached_power_always: bool,
    pub max_characters: i64,
    pub full_board: FullBoard,
    pub life_amount: Option<i64>,
    pub life_loss: LifeLoss,
    pub empty_deck: EmptyDeck,
    pub first_attack_turn: i64,
    pub attack_targets: Vec<AttackTarget>,
    pub attacks_when_played: bool,
    pub tie_hits: bool,
    pub weaker_attacker_falls: bool,
    pub takes_only_target: bool,
    pub turn: PhaseGraph,
    pub attack: PhaseGraph,
    /// What the game calls Energy and a K.O., for the log.
    pub leader_word: String,
    pub energy_word: String,
    pub knocked_out_word: String,
    pub life_word: String,
    pub trash_word: String,
    pub counter_word: String,
    pub trigger_word: String,
    pub characters_word: String,
    pub keyword_names: Obj,
}

impl GameRules {
    /// What the game calls `keyword`.
    pub fn keyword_word(&self, keyword: crate::cards::CardKeyword) -> String {
        use crate::cards::CardKeyword::*;
        if let Some(name) = opt_str(&self.keyword_names, keyword.name()) {
            return name.trim().to_string();
        }
        let fixed = match keyword {
            Rush => "Rush",
            Blocker => "Blocker",
            DoubleAttack => "Double Attack",
            Banish => "Banish",
            Evasive => "Evasive",
            Steadfast => "Steadfast",
            RushCharacters => "Rush: Characters",
            AttacksActive => "Attacks Active",
            DrawsAttacks => "Draws Attacks",
            BattleProof => "No K.O. in Battle",
            EffectProof => "Opponent Can't Remove",
            KoProof => "No K.O. by Opponent Effects",
            RestProof => "Opponent Can't Rest",
            CannotAttack => "Cannot Attack",
            CannotBlock => "Cannot Block",
            CannotBeRested => "Cannot Be Rested",
            StaysRested => "Stays Rested",
            Silenced => "Silenced",
            MoreAttributes => "Extra Attribute",
            CheaperNextPlay => "Cheaper Next Play",
            PlaysRested => return format!("{} Arrive Rested", self.characters_word),
            NoOnPlay => "On Play Is Off",
            TakesNewEnergy => return format!("Takes New {}", self.energy_word),
            NotPlayedByEffects => "Not Played by Effects",
            PaysToAttack => "Trashes Cards to Attack",
            EnergyStaysRested => return format!("{} Stays Rested", self.energy_word),
            GivenAbility => "Extra Ability",
        };
        fixed.to_string()
    }

    pub fn from_json(json: &Obj) -> GameRules {
        let part = |key: &str| opt_obj(json, key).cloned().unwrap_or_default();
        let (deck, setup, energy, board, life, combat, choices, words) =
            (part("deck"), part("setup"), part("energy"), part("board"), part("life"), part("combat"), part("choices"), part("words"));
        let min_deck_size = req_int(&deck, "minSize");
        GameRules {
            id: req_str(json, "id").to_string(),
            name: req_str(json, "name").to_string(),
            min_deck_size,
            max_deck_size: opt_int(&deck, "maxSize").unwrap_or(min_deck_size),
            copies: req_int(&deck, "copies"),
            leader_colors: opt_bool(&deck, "leaderColors"),
            opening_hand: req_int(&setup, "hand"),
            extra_cards_for_second: opt_int(&setup, "extraForSecond").unwrap_or(0),
            can_mulligan: opt_bool(&setup, "mulligan"),
            chooses_turn_order: opt_bool(&setup, "chooseTurnOrder"),
            max_energy: req_int(&energy, "max"),
            attached_power: opt_int(&energy, "attachedPower").unwrap_or(0),
            attached_power_always: opt_bool(&energy, "attachedPowerAlways"),
            max_characters: req_int(&board, "characters"),
            full_board: FullBoard::from_name(req_str(&board, "whenFull")),
            life_amount: opt_int(&life, "amount"),
            life_loss: LifeLoss::from_name(req_str(&life, "lose")),
            empty_deck: EmptyDeck::from_name(req_str(&deck, "empty")),
            first_attack_turn: opt_int(&combat, "firstTurn").unwrap_or(1),
            attack_targets: str_list(&combat, "targets").map(AttackTarget::from_name).collect(),
            attacks_when_played: opt_bool(&combat, "whenPlayed"),
            tie_hits: opt_bool(&combat, "tieHits"),
            weaker_attacker_falls: opt_bool(&combat, "weakerAttackerFalls"),
            takes_only_target: opt_bool(&choices, "takeOnlyTarget"),
            turn: PhaseGraph::from_json(obj(&json["turn"])),
            attack: PhaseGraph::from_json(obj(&json["attack"])),
            leader_word: opt_str(&words, "leader").unwrap_or("Leader").trim().to_string(),
            energy_word: opt_str(&words, "energy").unwrap_or("Energy").trim().to_string(),
            knocked_out_word: opt_str(&words, "knockedOut").unwrap_or("KO").trim().to_string(),
            life_word: opt_str(&words, "life").unwrap_or("Life").trim().to_string(),
            trash_word: opt_str(&words, "trash").unwrap_or("Trash").trim().to_string(),
            counter_word: opt_str(&words, "counter").unwrap_or("Counter").trim().to_string(),
            trigger_word: opt_str(&words, "trigger").unwrap_or("Trigger").trim().to_string(),
            characters_word: match opt_str(&words, "characters") {
                Some(word) => word.trim().to_string(),
                None => format!("{}s", opt_str(&words, "character").unwrap_or("Character").trim()),
            },
            keyword_names: part("keywordNames"),
        }
    }

    /// How many cards a player gets before the first turn.
    pub fn dealt(&self, leader_life: i64) -> i64 {
        self.opening_hand + self.extra_cards_for_second + self.life_amount.unwrap_or(leader_life)
    }

    pub fn uses(&self, action: RulesAction) -> bool {
        self.turn.phases.iter().chain(&self.attack.phases).any(|phase| phase.actions.contains(&action))
    }
}
