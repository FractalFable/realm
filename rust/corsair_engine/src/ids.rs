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

    /// A text that names no card of a match. No card has it, so a move with
    /// it is refused where Dart refuses a text that it does not know.
    pub const UNKNOWN: Iid = Iid(3);

    /// The most cards of a deck that have a number of their own.
    const MOST: usize = (0xfffd - 4) / 2;

    /// The card that Dart calls `text`. Only the exact text that
    /// [`Iid::text`] writes names a card: in Dart `p1_007` is not `p1_7`.
    /// Everything else is [`Iid::UNKNOWN`], and nothing panics, because the
    /// text can come from outside.
    pub fn parse(text: &str) -> Iid {
        match text {
            "" => return Iid::NONE,
            "energy_active" => return Iid::ACTIVE_ENERGY,
            "energy_rested" => return Iid::RESTED_ENERGY,
            _ => {}
        }
        let Some((seat, rest)) = text.split_once('_') else { return Iid::UNKNOWN };
        let seat = match seat {
            "p1" => Seat::P1,
            "p2" => Seat::P2,
            _ => return Iid::UNKNOWN,
        };
        if rest == "leader" {
            return Iid::leader(seat);
        }
        let plain = !rest.is_empty() && rest.len() <= 5 && rest.bytes().all(|digit| digit.is_ascii_digit()) && (rest == "0" || !rest.starts_with('0'));
        match rest.parse::<usize>() {
            Ok(index) if plain && index <= Iid::MOST => Iid::of_deck(seat, index),
            _ => Iid::UNKNOWN,
        }
    }

    /// The card that `text` names in what Rust or the catalog wrote, where
    /// a text that names none is a mistake and not a move to refuse.
    pub fn known(text: &str) -> Iid {
        match Iid::parse(text) {
            Iid::UNKNOWN => panic!("unknown card of a match: {text}"),
            id => id,
        }
    }

    pub fn text(self) -> String {
        match self.0 {
            0 => String::new(),
            3 => "?".into(),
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

    #[test]
    fn knows_no_card_by_another_text() {
        for text in ["zzz", "p1", "p1_", "p3_1", "P1_1", "p1_007", "p1_+7", "p1_-1", "p1_1 ", "p1_32768", "p1_65536", "p1_99999", "p1_1_2", "_1", "p1_Leader", "?"] {
            assert_eq!(Iid::parse(text), Iid::UNKNOWN, "{text}");
        }
        assert_ne!(Iid::parse("p1_32760"), Iid::UNKNOWN);
        assert_ne!(Iid::parse("p1_32760"), Iid::parse("p2_32760"));
        assert_ne!(Iid::parse("p2_32764"), Iid::RESTED_ENERGY);
    }
}
