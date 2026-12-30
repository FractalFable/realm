//! `TargetFilter` and the enums around it, from `ability.dart`.

use std::rc::Rc;

use crate::cards::{CardAttribute, CardColor, CardKeyword, CardType};
use crate::ids::Iid;
use crate::json::*;
use crate::named;

named!(AbilityTrigger {
    OnPlay = "onPlay",
    WhenAttacking = "whenAttacking",
    OnBlock = "onBlock",
    OnKo = "onKO",
    ActivateMain = "activateMain",
    Counter = "counter",
    LifeTrigger = "lifeTrigger",
    EndOfTurn = "endOfTurn",
    YourTurnAura = "yourTurnAura",
    Continuous = "continuous",
    OnOpponentAttack = "onOpponentAttack",
    OnAttacked = "onAttacked",
    EndOfOpponentTurn = "endOfOpponentTurn",
    OnRested = "onRested",
    OnAttackDamage = "onAttackDamage",
    OnBattleKo = "onBattleKo",
    OnBattle = "onBattle",
    OnBattleEnd = "onBattleEnd",
    OnCharacterKo = "onCharacterKo",
    OnCharacterLeft = "onCharacterLeft",
    OnCharacterPlayed = "onCharacterPlayed",
    OnEventPlayed = "onEventPlayed",
    OnLifeLost = "onLifeLost",
    OnBlockerUsed = "onBlockerUsed",
    OnLifeTriggerUsed = "onLifeTriggerUsed",
    OnEnergyReturned = "onEnergyReturned",
    OnHandTrashed = "onHandTrashed",
    OnDraw = "onDraw",
    OnEnergyAttached = "onEnergyAttached",
    OnGameStart = "onGameStart",
    InsteadOfKo = "insteadOfKo",
    InsteadOfLeaving = "insteadOfLeaving",
    OnDamage = "onDamage",
    InsteadOfRest = "insteadOfRest",
    InsteadOfDamage = "insteadOfDamage",
});

impl AbilityTrigger {
    pub fn replaces(self) -> bool {
        use AbilityTrigger::*;
        matches!(self, InsteadOfKo | InsteadOfLeaving | InsteadOfRest | InsteadOfDamage)
    }
    pub fn needs_watch(self) -> bool {
        use AbilityTrigger::*;
        matches!(
            self,
            OnBattle | OnBattleEnd | OnCharacterKo | OnCharacterLeft | OnCharacterPlayed | OnEventPlayed | OnLifeLost | OnBlockerUsed | OnLifeTriggerUsed
        )
    }
    pub fn counts(self) -> bool {
        use AbilityTrigger::*;
        matches!(self, OnEnergyReturned | OnHandTrashed | OnDraw)
    }
}

named!(AbilityCause {
    Effect = "effect",
    OwnEffect = "ownEffect",
    OpponentEffect = "opponentEffect",
    OpponentCharacter = "opponentCharacter",
    Battle = "battle",
    Ko = "ko",
});
named!(TargetOwner { Me = "self", Opponent = "opponent", Any = "any" });
named!(TargetZone {
    Leader = "leader",
    Character = "character",
    LeaderOrCharacter = "leaderOrCharacter",
    Field = "field",
    Hand = "hand",
    Trash = "trash",
    Life = "life",
    DeckTop = "deckTop",
});

impl TargetZone {
    pub fn is_in_play(self) -> bool {
        use TargetZone::*;
        matches!(self, Leader | Character | LeaderOrCharacter | Field)
    }
}

named!(ModifierDuration {
    ThisBattle = "thisBattle",
    ThisTurn = "thisTurn",
    UntilStartOfNextTurn = "untilStartOfNextTurn",
    UntilEndOfOpponentTurn = "untilEndOfOpponentTurn",
    UntilEndOfNextTurn = "untilEndOfNextTurn",
    Continuous = "continuous",
});

impl ModifierDuration {
    /// The duration of a step, which is continuous if it names none.
    pub fn of(json: &Obj) -> ModifierDuration {
        Self::opt(json, "duration").unwrap_or(ModifierDuration::Continuous)
    }
}

named!(Countable {
    Life = "life",
    FaceUpLife = "faceUpLife",
    Hand = "hand",
    Deck = "deck",
    Trash = "trash",
    Characters = "characters",
    LifeAndHand = "lifeAndHand",
    CharacterCost = "characterCost",
    RestedCards = "restedCards",
    Energy = "energy",
    ActiveEnergy = "activeEnergy",
    RestedEnergy = "restedEnergy",
    AttachedEnergy = "attachedEnergy",
});

#[derive(Clone, PartialEq, Debug)]
pub struct CountedNumber {
    pub of: Countable,
    pub owner: TargetOwner,
}

impl CountedNumber {
    pub fn from_json(json: &Obj) -> CountedNumber {
        CountedNumber { of: Countable::from_name(req_str(json, "of")), owner: TargetOwner::opt(json, "owner").unwrap_or(TargetOwner::Me) }
    }
    pub fn to_json(&self) -> J {
        serde_json::json!({"of": self.of.name(), "owner": self.owner.name()})
    }
}

pub type Text = Rc<str>;

fn texts(json: &Obj, key: &str) -> Vec<Text> {
    let mut all: Vec<Text> = Vec::new();
    for text in str_list(json, key) {
        // A set in Dart: the first of two that are the same stays.
        if !all.iter().any(|known| &**known == text) {
            all.push(text.into());
        }
    }
    all
}

fn named_set<T: PartialEq>(json: &Obj, key: &str, read: fn(&str) -> T) -> Vec<T> {
    let mut all = Vec::new();
    for text in str_list(json, key) {
        let value = read(text);
        if !all.contains(&value) {
            all.push(value);
        }
    }
    all
}

pub fn ids(json: &Obj, key: &str) -> Vec<Iid> {
    named_set(json, key, Iid::known)
}

pub fn ids_json(ids: &[Iid]) -> J {
    J::Array(ids.iter().map(|id| J::String(id.text())).collect())
}

fn texts_json(texts: &[Text]) -> J {
    J::Array(texts.iter().map(|text| J::String(text.to_string())).collect())
}

/// Which cards an effect or a condition is about. A set in Dart is a list
/// without repeats here, in the same order.
#[derive(Clone, PartialEq, Debug)]
pub struct TargetFilter {
    pub owner: TargetOwner,
    pub zone: TargetZone,
    pub card_types: Vec<CardType>,
    pub max_cost: Option<i64>,
    pub max_power: Option<i64>,
    pub required_trait: Option<Text>,
    pub required_color: Option<CardColor>,
    pub must_be_rested: bool,
    pub must_be_active: bool,
    pub exclude_self: bool,
    pub only_self: bool,
    pub in_battle_with_self: bool,
    pub min_cost: Option<i64>,
    pub min_power: Option<i64>,
    pub any_traits: Vec<Text>,
    pub names: Vec<Text>,
    pub excluded_names: Vec<Text>,
    pub required_attribute: Option<CardAttribute>,
    pub required_keyword: Option<CardKeyword>,
    pub has_life_trigger: Option<bool>,
    pub without_effect: bool,
    pub trait_contains: Option<Text>,
    pub min_base_cost: Option<i64>,
    pub max_base_cost: Option<i64>,
    pub min_base_power: Option<i64>,
    pub max_base_power: Option<i64>,
    pub multicolored: bool,
    pub or_zone: Option<TargetZone>,
    pub any_of: Vec<TargetFilter>,
    pub max_cost_of: Option<CountedNumber>,
    pub min_attached_energy: i64,
    pub chosen: bool,
    pub chosen_ids: Option<Vec<Iid>>,
    pub not_chosen: bool,
    pub excluded_ids: Vec<Iid>,
    pub other_color_than_chosen: bool,
    pub without_colors: Vec<CardColor>,
    pub paid: bool,
    pub named_as_paid: bool,
    pub cost_is_attached_energy: bool,
    pub without_counter: bool,
    pub without_trigger: Option<AbilityTrigger>,
    pub without_attribute: Option<CardAttribute>,
    pub without_keyword: Option<CardKeyword>,
    pub without_trait_contains: Option<Text>,
    pub attacking: bool,
    pub attacked: bool,
    pub trigger_card: bool,
    pub different_names: bool,
    pub max_total_cost: Option<i64>,
    pub max_total_power: Option<i64>,
    /// Only these cards. The engine sets it, and it is not part of the JSON.
    pub only_ids: Option<Vec<Iid>>,
}

impl TargetFilter {
    pub fn new(owner: TargetOwner, zone: TargetZone) -> TargetFilter {
        TargetFilter {
            owner,
            zone,
            card_types: Vec::new(),
            max_cost: None,
            max_power: None,
            required_trait: None,
            required_color: None,
            must_be_rested: false,
            must_be_active: false,
            exclude_self: false,
            only_self: false,
            in_battle_with_self: false,
            min_cost: None,
            min_power: None,
            any_traits: Vec::new(),
            names: Vec::new(),
            excluded_names: Vec::new(),
            required_attribute: None,
            required_keyword: None,
            has_life_trigger: None,
            without_effect: false,
            trait_contains: None,
            min_base_cost: None,
            max_base_cost: None,
            min_base_power: None,
            max_base_power: None,
            multicolored: false,
            or_zone: None,
            any_of: Vec::new(),
            max_cost_of: None,
            min_attached_energy: 0,
            chosen: false,
            chosen_ids: None,
            not_chosen: false,
            excluded_ids: Vec::new(),
            other_color_than_chosen: false,
            without_colors: Vec::new(),
            paid: false,
            named_as_paid: false,
            cost_is_attached_energy: false,
            without_counter: false,
            without_trigger: None,
            without_attribute: None,
            without_keyword: None,
            without_trait_contains: None,
            attacking: false,
            attacked: false,
            trigger_card: false,
            different_names: false,
            max_total_cost: None,
            max_total_power: None,
            only_ids: None,
        }
    }

    pub fn from_json(json: &Obj) -> TargetFilter {
        Self::read(json, TargetOwner::from_name(req_str(json, "owner")), TargetZone::from_name(req_str(json, "zone")))
    }

    pub fn opt(json: &Obj, key: &str) -> Option<TargetFilter> {
        opt_obj(json, key).map(Self::from_json)
    }

    pub fn req(json: &Obj, key: &str) -> TargetFilter {
        Self::opt(json, key).unwrap_or_else(|| panic!("expected a filter at {key}"))
    }

    fn read(json: &Obj, owner: TargetOwner, zone: TargetZone) -> TargetFilter {
        let text = |key: &str| opt_str(json, key).map(Text::from);
        TargetFilter {
            owner,
            zone,
            card_types: named_set(json, "cardTypes", CardType::from_name),
            max_cost: opt_int(json, "maxCost"),
            max_power: opt_int(json, "maxPower"),
            required_trait: text("requiredTrait"),
            required_color: CardColor::opt(json, "requiredColor"),
            must_be_rested: opt_bool(json, "mustBeRested"),
            must_be_active: opt_bool(json, "mustBeActive"),
            exclude_self: opt_bool(json, "excludeSelf"),
            only_self: opt_bool(json, "onlySelf"),
            in_battle_with_self: opt_bool(json, "inBattleWithSelf"),
            min_cost: opt_int(json, "minCost"),
            min_power: opt_int(json, "minPower"),
            any_traits: texts(json, "anyTraits"),
            names: texts(json, "names"),
            excluded_names: texts(json, "excludedNames"),
            required_attribute: CardAttribute::opt(json, "requiredAttribute"),
            required_keyword: CardKeyword::opt(json, "requiredKeyword"),
            has_life_trigger: if has(json, "hasLifeTrigger") { Some(opt_bool(json, "hasLifeTrigger")) } else { None },
            without_effect: opt_bool(json, "withoutEffect"),
            trait_contains: text("traitContains"),
            min_base_cost: opt_int(json, "minBaseCost"),
            max_base_cost: opt_int(json, "maxBaseCost"),
            min_base_power: opt_int(json, "minBasePower"),
            max_base_power: opt_int(json, "maxBasePower"),
            multicolored: opt_bool(json, "multicolored"),
            or_zone: TargetZone::opt(json, "orZone"),
            any_of: opt_list(json, "anyOf").iter().map(|raw| Self::read(obj(raw), owner, zone)).collect(),
            max_cost_of: opt_obj(json, "maxCostOf").map(CountedNumber::from_json),
            min_attached_energy: opt_int(json, "minAttachedEnergy").unwrap_or(0),
            chosen: opt_bool(json, "chosen"),
            chosen_ids: if has(json, "chosenIds") { Some(ids(json, "chosenIds")) } else { None },
            not_chosen: opt_bool(json, "notChosen"),
            excluded_ids: ids(json, "excludedIds"),
            other_color_than_chosen: opt_bool(json, "otherColorThanChosen"),
            without_colors: named_set(json, "withoutColors", CardColor::from_name),
            paid: opt_bool(json, "paid"),
            named_as_paid: opt_bool(json, "namedAsPaid"),
            cost_is_attached_energy: opt_bool(json, "costIsAttachedEnergy"),
            without_counter: opt_bool(json, "withoutCounter"),
            without_trigger: AbilityTrigger::opt(json, "withoutTrigger"),
            without_attribute: CardAttribute::opt(json, "withoutAttribute"),
            without_keyword: CardKeyword::opt(json, "withoutKeyword"),
            without_trait_contains: text("withoutTraitContains"),
            attacking: opt_bool(json, "attacking"),
            attacked: opt_bool(json, "attacked"),
            trigger_card: opt_bool(json, "triggerCard"),
            different_names: opt_bool(json, "differentNames"),
            max_total_cost: opt_int(json, "maxTotalCost"),
            max_total_power: opt_int(json, "maxTotalPower"),
            only_ids: None,
        }
    }

    pub fn is_about_all(&self) -> bool {
        self.different_names || self.max_total_cost.is_some() || self.max_total_power.is_some()
    }

    pub fn zones(&self) -> impl Iterator<Item = TargetZone> {
        [Some(self.zone), self.or_zone].into_iter().flatten()
    }

    /// Whether it asks for nothing but where the cards are, which types they
    /// have, and whether it is the card itself.
    pub fn is_without_limits(&self) -> bool {
        obj(&self.to_json()).keys().all(|key| matches!(key.as_str(), "owner" | "zone" | "cardTypes" | "onlySelf"))
    }

    pub fn to_json(&self) -> J {
        let mut json = Obj::new();
        let mut put = |key: &str, value: J| {
            json.insert(key.to_string(), value);
        };
        put("owner", self.owner.name().into());
        put("zone", self.zone.name().into());
        if !self.card_types.is_empty() {
            put("cardTypes", self.card_types.iter().map(|t| t.name()).collect::<Vec<_>>().into());
        }
        let int = |put: &mut dyn FnMut(&str, J), key: &str, value: Option<i64>| {
            if let Some(value) = value {
                put(key, value.into());
            }
        };
        let flag = |put: &mut dyn FnMut(&str, J), key: &str, value: bool| {
            if value {
                put(key, true.into());
            }
        };
        let text = |put: &mut dyn FnMut(&str, J), key: &str, value: &Option<Text>| {
            if let Some(value) = value {
                put(key, value.to_string().into());
            }
        };
        let name = |put: &mut dyn FnMut(&str, J), key: &str, value: Option<&'static str>| {
            if let Some(value) = value {
                put(key, value.into());
            }
        };
        int(&mut put, "maxCost", self.max_cost);
        int(&mut put, "maxPower", self.max_power);
        text(&mut put, "requiredTrait", &self.required_trait);
        name(&mut put, "requiredColor", self.required_color.map(|c| c.name()));
        flag(&mut put, "mustBeRested", self.must_be_rested);
        flag(&mut put, "mustBeActive", self.must_be_active);
        flag(&mut put, "excludeSelf", self.exclude_self);
        flag(&mut put, "onlySelf", self.only_self);
        flag(&mut put, "inBattleWithSelf", self.in_battle_with_self);
        int(&mut put, "minCost", self.min_cost);
        int(&mut put, "minPower", self.min_power);
        if !self.any_traits.is_empty() {
            put("anyTraits", texts_json(&self.any_traits));
        }
        if !self.names.is_empty() {
            put("names", texts_json(&self.names));
        }
        if !self.excluded_names.is_empty() {
            put("excludedNames", texts_json(&self.excluded_names));
        }
        name(&mut put, "requiredAttribute", self.required_attribute.map(|a| a.name()));
        name(&mut put, "requiredKeyword", self.required_keyword.map(|k| k.name()));
        if let Some(value) = self.has_life_trigger {
            put("hasLifeTrigger", value.into());
        }
        flag(&mut put, "withoutEffect", self.without_effect);
        text(&mut put, "traitContains", &self.trait_contains);
        int(&mut put, "minBaseCost", self.min_base_cost);
        int(&mut put, "maxBaseCost", self.max_base_cost);
        int(&mut put, "minBasePower", self.min_base_power);
        int(&mut put, "maxBasePower", self.max_base_power);
        flag(&mut put, "multicolored", self.multicolored);
        name(&mut put, "orZone", self.or_zone.map(|z| z.name()));
        if !self.any_of.is_empty() {
            let inner = self.any_of.iter().map(|filter| {
                let mut json = filter.to_json();
                let map = json.as_object_mut().unwrap();
                map.remove("owner");
                map.remove("zone");
                json
            });
            put("anyOf", J::Array(inner.collect()));
        }
        if let Some(number) = &self.max_cost_of {
            put("maxCostOf", number.to_json());
        }
        if self.min_attached_energy > 0 {
            put("minAttachedEnergy", self.min_attached_energy.into());
        }
        flag(&mut put, "withoutCounter", self.without_counter);
        name(&mut put, "withoutTrigger", self.without_trigger.map(|t| t.name()));
        name(&mut put, "withoutAttribute", self.without_attribute.map(|a| a.name()));
        name(&mut put, "withoutKeyword", self.without_keyword.map(|k| k.name()));
        text(&mut put, "withoutTraitContains", &self.without_trait_contains);
        flag(&mut put, "attacking", self.attacking);
        flag(&mut put, "attacked", self.attacked);
        flag(&mut put, "triggerCard", self.trigger_card);
        flag(&mut put, "differentNames", self.different_names);
        int(&mut put, "maxTotalCost", self.max_total_cost);
        int(&mut put, "maxTotalPower", self.max_total_power);
        flag(&mut put, "chosen", self.chosen);
        if let Some(ids) = &self.chosen_ids {
            put("chosenIds", ids_json(ids));
        }
        flag(&mut put, "notChosen", self.not_chosen);
        if !self.excluded_ids.is_empty() {
            put("excludedIds", ids_json(&self.excluded_ids));
        }
        flag(&mut put, "otherColorThanChosen", self.other_color_than_chosen);
        if !self.without_colors.is_empty() {
            put("withoutColors", self.without_colors.iter().map(|c| c.name()).collect::<Vec<_>>().into());
        }
        flag(&mut put, "paid", self.paid);
        flag(&mut put, "namedAsPaid", self.named_as_paid);
        flag(&mut put, "costIsAttachedEnergy", self.cost_is_attached_energy);
        J::Object(json)
    }
}
