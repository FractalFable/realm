//! `SeededRng` of `rng.dart`: xorshift32, so that the same seed gives the same
//! match.

const DEFAULT_NON_ZERO: u32 = 0x6D2B79F5;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Rng {
    pub state: u32,
}

impl Rng {
    /// Dart takes the low 32 bits of any integer.
    pub fn new(seed: i64) -> Rng {
        let state = seed as u32;
        Rng { state: if state == 0 { DEFAULT_NON_ZERO } else { state } }
    }

    pub fn next_u32(&mut self) -> u32 {
        let mut x = self.state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.state = if x == 0 { DEFAULT_NON_ZERO } else { x };
        self.state
    }

    pub fn next_int(&mut self, max: u32) -> u32 {
        assert!(max > 0, "max must be positive");
        self.next_u32() % max
    }

    pub fn shuffle<T>(&mut self, items: &mut [T]) {
        for i in (1..items.len()).rev() {
            let j = self.next_int(i as u32 + 1) as usize;
            items.swap(i, j);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zero_is_never_a_state() {
        assert_eq!(Rng::new(0).state, DEFAULT_NON_ZERO);
        assert_eq!(Rng::new(1 << 32).state, DEFAULT_NON_ZERO);
    }

    #[test]
    fn gives_the_numbers_of_xorshift32() {
        let mut rng = Rng::new(1);
        assert_eq!(rng.next_u32(), 270369);
        assert_eq!(rng.next_u32(), 67634689);
    }
}
