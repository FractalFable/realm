//! `GameAction` of `game_engine.dart`: what a player does.

use crate::ids::Iid;
use crate::json::*;

#[derive(Clone, PartialEq, Eq, Hash, Debug)]
pub enum Action {
    ChooseTurnOrder { go_first: bool },
    Mulligan { keep_hand: bool },
    AttachEnergy { target: Iid, amount: i64 },
    PlayCard { hand: Iid, trash_character: Option<Iid> },
    ActivateAbility { source: Iid, ability_id: String },
    DeclareAttack { attacker: Iid, target: Iid },
    DeclareBlocker { blocker: Option<Iid> },
    PlayCounter { hand: Iid },
    PassCounter,
    ResolveLifeTrigger { activate: bool },
    SelectTargets { targets: Vec<Iid> },
    SelectRevealed { chosen: Option<Iid> },
    ConfirmAbility { use_it: bool, index: Option<i64>, all: bool },
    ChooseOption { index: i64 },
    ArrangeCards { top: Vec<Iid>, bottom: Vec<Iid> },
    EndMainPhase,
    Concede,
}

fn id(json: &Obj, key: &str) -> Iid {
    Iid::parse(req_str(json, key))
}

fn opt_id(json: &Obj, key: &str) -> Option<Iid> {
    opt_str(json, key).map(Iid::parse)
}

fn id_list(json: &Obj, key: &str) -> Vec<Iid> {
    str_list(json, key).map(Iid::parse).collect()
}

fn ids_json(ids: &[Iid]) -> J {
    J::Array(ids.iter().map(|id| id.text().into()).collect())
}

impl Action {
    pub fn from_json(json: &Obj) -> Action {
        match req_str(json, "kind") {
            "chooseTurnOrder" => Action::ChooseTurnOrder { go_first: opt_bool(json, "goFirst") },
            "mulligan" => Action::Mulligan { keep_hand: opt_bool(json, "keepHand") },
            "attachEnergy" | "attachDon" => Action::AttachEnergy { target: id(json, "targetInstanceId"), amount: opt_int(json, "amount").unwrap_or(1) },
            "playCard" => Action::PlayCard { hand: id(json, "handInstanceId"), trash_character: opt_id(json, "trashCharacterInstanceId") },
            "activateAbility" => Action::ActivateAbility { source: id(json, "sourceInstanceId"), ability_id: req_str(json, "abilityId").to_string() },
            "declareAttack" => Action::DeclareAttack { attacker: id(json, "attackerInstanceId"), target: id(json, "targetInstanceId") },
            "declareBlocker" => Action::DeclareBlocker { blocker: opt_id(json, "blockerInstanceId") },
            "playCounter" => Action::PlayCounter { hand: id(json, "handInstanceId") },
            "passCounter" => Action::PassCounter,
            "resolveLifeTrigger" => Action::ResolveLifeTrigger { activate: opt_bool(json, "activateTrigger") },
            "selectTargets" => Action::SelectTargets { targets: id_list(json, "targetInstanceIds") },
            "selectRevealed" => Action::SelectRevealed { chosen: opt_id(json, "chosenInstanceId") },
            "confirmAbility" => Action::ConfirmAbility { use_it: opt_bool(json, "use"), index: opt_int(json, "index"), all: opt_bool(json, "all") },
            "chooseOption" => Action::ChooseOption { index: req_int(json, "index") },
            "arrangeCards" => Action::ArrangeCards { top: id_list(json, "top"), bottom: id_list(json, "bottom") },
            "endMainPhase" => Action::EndMainPhase,
            "concede" => Action::Concede,
            other => panic!("unknown action: {other}"),
        }
    }
}

impl Action {
    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        macro_rules! put {
            ($key:literal, $value:expr) => {
                json.insert($key.into(), $value.into())
            };
        }
        match self {
            Action::ChooseTurnOrder { go_first } => {
                put!("kind", "chooseTurnOrder");
                put!("goFirst", *go_first);
            }
            Action::Mulligan { keep_hand } => {
                put!("kind", "mulligan");
                put!("keepHand", *keep_hand);
            }
            Action::AttachEnergy { target, amount } => {
                put!("kind", "attachEnergy");
                put!("targetInstanceId", target.text());
                put!("amount", *amount);
            }
            Action::PlayCard { hand, trash_character } => {
                put!("kind", "playCard");
                put!("handInstanceId", hand.text());
                if let Some(id) = trash_character {
                    put!("trashCharacterInstanceId", id.text());
                }
            }
            Action::ActivateAbility { source, ability_id } => {
                put!("kind", "activateAbility");
                put!("sourceInstanceId", source.text());
                put!("abilityId", ability_id.clone());
            }
            Action::DeclareAttack { attacker, target } => {
                put!("kind", "declareAttack");
                put!("attackerInstanceId", attacker.text());
                put!("targetInstanceId", target.text());
            }
            Action::DeclareBlocker { blocker } => {
                put!("kind", "declareBlocker");
                if let Some(id) = blocker {
                    put!("blockerInstanceId", id.text());
                }
            }
            Action::PlayCounter { hand } => {
                put!("kind", "playCounter");
                put!("handInstanceId", hand.text());
            }
            Action::PassCounter => {
                put!("kind", "passCounter");
            }
            Action::ResolveLifeTrigger { activate } => {
                put!("kind", "resolveLifeTrigger");
                put!("activateTrigger", *activate);
            }
            Action::SelectTargets { targets } => {
                put!("kind", "selectTargets");
                put!("targetInstanceIds", ids_json(targets));
            }
            Action::SelectRevealed { chosen } => {
                put!("kind", "selectRevealed");
                if let Some(id) = chosen {
                    put!("chosenInstanceId", id.text());
                }
            }
            Action::ConfirmAbility { use_it, index, all } => {
                put!("kind", "confirmAbility");
                put!("use", *use_it);
                if let Some(index) = index {
                    put!("index", *index);
                }
                if *all {
                    put!("all", true);
                }
            }
            Action::ChooseOption { index } => {
                put!("kind", "chooseOption");
                put!("index", *index);
            }
            Action::ArrangeCards { top, bottom } => {
                put!("kind", "arrangeCards");
                put!("top", ids_json(top));
                put!("bottom", ids_json(bottom));
            }
            Action::EndMainPhase => {
                put!("kind", "endMainPhase");
            }
            Action::Concede => {
                put!("kind", "concede");
            }
        }
        J::Object(json)
    }
}
