use crate::{
    IBig,
    generators::{Generator, integers},
};

/// Borrow the current local case for the duration of the callback.
pub struct TestCase<'a>(pub(crate) &'a engine::TestCase);

impl std::ops::Deref for TestCase<'_> {
    type Target = engine::TestCase;
    fn deref(&self) -> &Self::Target {
        self.0
    }
}

impl TestCase<'_> {
    pub fn draw<T>(&self, generator: impl Generator<T>) -> T {
        generator.do_draw(self)
    }

    pub fn draw_silent<T>(&self, generator: impl Generator<T>) -> T {
        self.draw(generator)
    }

    pub fn integer(&self, lo: i128, hi: i128) -> i128 {
        self.draw(integers::<i128>().min_value(lo).max_value(hi))
    }

    pub(crate) fn generate_integer_i64(&self, lo: i64, hi: i64) -> i64 {
        self.0.integer(lo.into(), hi.into()) as i64
    }

    // The public integer builders encode both signed and unsigned bounds in 17
    // sign-extended bytes. Preserve compact choices for mutation and shrinking.
    pub(crate) fn generate_integer_le17(&self, lo: &[u8], hi: &[u8]) -> [u8; 17] {
        let lo = IBig::from_le_bytes(lo);
        let hi = IBig::from_le_bytes(hi);
        let value = match (i128::try_from(&lo), i128::try_from(&hi)) {
            (Ok(a), Ok(b))
                if a >= i64::MIN as i128
                    && b <= u64::MAX as i128
                    && a.abs_diff(b) <= u64::MAX as u128 =>
            {
                IBig::from(self.0.integer(a, b))
            }
            _ => self.0.big_integer(lo, hi),
        };
        let mut result = [if value < IBig::ZERO { 0xff } else { 0 }; 17];
        let bytes = value.to_le_bytes();
        result[..bytes.len()].copy_from_slice(&bytes);
        result
    }

    pub(crate) fn generate_boolean(&self, p: f64) -> bool {
        self.0.draw(engine::generators::weighted_booleans(p))
    }
}
