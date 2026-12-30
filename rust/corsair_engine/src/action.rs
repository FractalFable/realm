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

/// As Dart reads it: a move without the list is no move.
fn id_list(json: &Obj, key: &str) -> Vec<Iid> {
    if !matches!(json.get(key), Some(J::Array(_))) {
        panic!("expected a list at {key}");
    }
    str_list(json, key).map(Iid::parse).collect()
}

fn ids_json(ids: &[Iid]) -> J {
    J::Array(ids.iter().map(|id| id.text().into()).collect())
}

impl Action {
    pub fn from_json(json: &Obj) -> Action {
        match req_str(json, "kind") {
            "chooseTurnOrder" => Action::ChooseTurnOrder { go_first: req_bool(json, "goFirst") },
            "mulligan" => Action::Mulligan { keep_hand: req_bool(json, "keepHand") },
            "attachEnergy" | "attachDon" => Action::AttachEnergy { target: id(json, "targetInstanceId"), amount: opt_int(json, "amount").unwrap_or(1) },
            "playCard" => Action::PlayCard { hand: id(json, "handInstanceId"), trash_character: opt_id(json, "trashCharacterInstanceId") },
            "activateAbility" => Action::ActivateAbility { source: id(json, "sourceInstanceId"), ability_id: req_str(json, "abilityId").to_string() },
            "declareAttack" => Action::DeclareAttack { attacker: id(json, "attackerInstanceId"), target: id(json, "targetInstanceId") },
            "declareBlocker" => Action::DeclareBlocker { blocker: opt_id(json, "blockerInstanceId") },
            "playCounter" => Action::PlayCounter { hand: id(json, "handInstanceId") },
            "passCounter" => Action::PassCounter,
            "resolveLifeTrigger" => Action::ResolveLifeTrigger { activate: req_bool(json, "activateTrigger") },
            "selectTargets" => Action::SelectTargets { targets: id_list(json, "targetInstanceIds") },
            "selectRevealed" => Action::SelectRevealed { chosen: opt_id(json, "chosenInstanceId") },
            "confirmAbility" => Action::ConfirmAbility { use_it: req_bool(json, "use"), index: opt_int(json, "index"), all: opt_bool(json, "all") },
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

#[cfg(test)]
mod tests {
    use super::*;

    fn read(text: &str) -> Option<Action> {
        let json: J = serde_json::from_str(text).unwrap();
        std::panic::catch_unwind(|| Action::from_json(obj(&json))).ok()
    }

    /// Dart's `GameAction.fromJson` throws at each of these, so Rust may
    /// not read a move out of them either.
    #[test]
    fn reads_no_move_where_dart_reads_none() {
        for text in [
            r#"{}"#,
            r#"{"kind":"fly"}"#,
            r#"{"kind":7}"#,
            r#"{"kind":"chooseTurnOrder"}"#,
            r#"{"kind":"chooseTurnOrder","goFirst":null}"#,
            r#"{"kind":"chooseTurnOrder","goFirst":"true"}"#,
            r#"{"kind":"mulligan"}"#,
            r#"{"kind":"resolveLifeTrigger"}"#,
            r#"{"kind":"confirmAbility"}"#,
            r#"{"kind":"confirmAbility","use":true,"all":1}"#,
            r#"{"kind":"confirmAbility","use":true,"index":"0"}"#,
            r#"{"kind":"attachEnergy"}"#,
            r#"{"kind":"attachEnergy","targetInstanceId":"p1_leader","amount":"2"}"#,
            r#"{"kind":"playCard"}"#,
            r#"{"kind":"playCard","handInstanceId":7}"#,
            r#"{"kind":"activateAbility","sourceInstanceId":"p1_1"}"#,
            r#"{"kind":"declareAttack","attackerInstanceId":"p1_1"}"#,
            r#"{"kind":"declareBlocker","blockerInstanceId":7}"#,
            r#"{"kind":"playCounter"}"#,
            r#"{"kind":"selectTargets"}"#,
            r#"{"kind":"selectTargets","targetInstanceIds":"p1_1"}"#,
            r#"{"kind":"selectTargets","targetInstanceIds":["p1_1",null]}"#,
            r#"{"kind":"chooseOption"}"#,
            r#"{"kind":"arrangeCards","top":[]}"#,
            r#"{"kind":"arrangeCards","bottom":[]}"#,
        ] {
            assert!(read(text).is_none(), "{text}");
        }
    }

    #[test]
    fn reads_a_move_without_what_dart_does_not_ask_for() {
        for text in [
            r#"{"kind":"confirmAbility","use":false}"#,
            r#"{"kind":"attachEnergy","targetInstanceId":"p1_leader"}"#,
            r#"{"kind":"playCard","handInstanceId":"p1_3"}"#,
            r#"{"kind":"declareBlocker"}"#,
            r#"{"kind":"selectRevealed"}"#,
            r#"{"kind":"selectTargets","targetInstanceIds":[]}"#,
            r#"{"kind":"arrangeCards","top":[],"bottom":[]}"#,
            r#"{"kind":"passCounter"}"#,
        ] {
            assert!(read(text).is_some(), "{text}");
        }
    }

    /// A card that no match has still makes a move, as in Dart, and the
    /// rules refuse it.
    #[test]
    fn reads_a_card_that_no_match_has_as_unknown() {
        let Some(Action::PlayCard { hand, .. }) = read(r#"{"kind":"playCard","handInstanceId":"p1_007"}"#) else { panic!() };
        assert_eq!(hand, Iid::UNKNOWN);
    }
}
