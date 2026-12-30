//! The enums of `card_catalog.dart`.

use crate::named;

named!(CardColor { Red = "red", Green = "green", Blue = "blue", Purple = "purple", Black = "black", Yellow = "yellow" });
named!(CardType { Leader = "leader", Character = "character", Event = "event", Stage = "stage" });
named!(CardAttribute { Strike = "strike", Slash = "slash", Ranged = "ranged", Special = "special", Wisdom = "wisdom" });
named!(CardKeyword {
    Rush = "rush",
    Blocker = "blocker",
    DoubleAttack = "doubleAttack",
    Banish = "banish",
    Evasive = "evasive",
    Steadfast = "steadfast",
    RushCharacters = "rushCharacters",
    AttacksActive = "attacksActive",
    DrawsAttacks = "drawsAttacks",
    BattleProof = "battleProof",
    EffectProof = "effectProof",
    KoProof = "koProof",
    RestProof = "restProof",
    CannotAttack = "cannotAttack",
    CannotBlock = "cannotBlock",
    CannotBeRested = "cannotBeRested",
    StaysRested = "staysRested",
    Silenced = "silenced",
    MoreAttributes = "moreAttributes",
    CheaperNextPlay = "cheaperNextPlay",
    PlaysRested = "playsRested",
    NoOnPlay = "noOnPlay",
    TakesNewEnergy = "takesNewEnergy",
    NotPlayedByEffects = "notPlayedByEffects",
    PaysToAttack = "paysToAttack",
    EnergyStaysRested = "energyStaysRested",
    GivenAbility = "givenAbility",
});

impl CardKeyword {
    pub fn is_of_leader(self) -> bool {
        use CardKeyword::*;
        matches!(self, CheaperNextPlay | PlaysRested | NoOnPlay | TakesNewEnergy | EnergyStaysRested | GivenAbility)
    }
    pub fn is_counted(self) -> bool {
        use CardKeyword::*;
        matches!(self, CheaperNextPlay | PaysToAttack | EnergyStaysRested)
    }
    pub fn hinders(self) -> bool {
        use CardKeyword::*;
        matches!(
            self,
            CannotAttack | CannotBlock | CannotBeRested | StaysRested | PlaysRested | NoOnPlay | PaysToAttack | EnergyStaysRested | Silenced
        )
    }
}
