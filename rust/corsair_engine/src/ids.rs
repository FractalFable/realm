//! Cards of a match by number. Dart names them `p1_leader` and `p1_17`.

use crate::named;

named!(Seat { P1 = "p1", P2 = "p2" });

impl Seat {
    pub fn opponent(self) -> Seat {
        match self {
            Seat::P1 => Seat::P2,
            Seat::P2 => Seat::P1,
        }
    }
    pub fn index(self) -> usize {
        self as usize
    }
}

/// One card of a match. `Iid::NONE` is Dart's empty ID.
#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Debug)]
pub struct Iid(pub u16);

impl Iid {
    pub const NONE: Iid = Iid(0);
    /// Energy that is not on a card, where a player chooses Energy among
    /// cards. Dart's `ReturnEnergyEffect.active` and `.rested`.
    pub const ACTIVE_ENERGY: Iid = Iid(u16::MAX);
    pub const RESTED_ENERGY: Iid = Iid(u16::MAX - 1);

    pub fn leader(seat: Seat) -> Iid {
        Iid(1 + seat as u16)
    }

    /// The card that was at `index` of the deck of `seat` after the shuffle.
    pub fn of_deck(seat: Seat, index: usize) -> Iid {
        Iid(4 + 2 * index as u16 + seat as u16)
    }

    pub fn parse(text: &str) -> Iid {
        match text {
            "" => return Iid::NONE,
            "energy_active" => return Iid::ACTIVE_ENERGY,
            "energy_rested" => return Iid::RESTED_ENERGY,
            _ => {}
        }
        let (seat, rest) = text.split_once('_').unwrap_or_else(|| panic!("unknown card of a match: {text}"));
        let seat = Seat::from_name(seat);
        match rest {
            "leader" => Iid::leader(seat),
            number => Iid::of_deck(seat, number.parse().unwrap_or_else(|_| panic!("unknown card of a match: {text}"))),
        }
    }

    pub fn text(self) -> String {
        match self.0 {
            0 => String::new(),
            1 => "p1_leader".into(),
            2 => "p2_leader".into(),
            u16::MAX => "energy_active".into(),
            0xfffe => "energy_rested".into(),
            n => format!("p{}_{}", 1 + (n & 1), (n - 4) / 2),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_what_it_writes() {
        for text in ["", "energy_active", "energy_rested", "p1_leader", "p2_leader", "p1_0", "p2_0", "p1_49", "p2_123"] {
            assert_eq!(Iid::parse(text).text(), text);
        }
    }
}
