use crate::{IBig, TestCase};
mod collections;
mod combinators;
mod generators;
mod misc;
mod numeric;
pub use collections::{VecGenerator, vecs};
pub use combinators::{OptionalGenerator, SampledFromGenerator, optional, sampled_from};
pub use generators::{FlatMapped, Generator, Mapped};
pub use misc::{BoolGenerator, JustGenerator, booleans, just, unit, weighted_booleans};
pub use numeric::{Float, FloatGenerator, Integer, IntegerGenerator, floats, integers};

// Upstream labels are FNV-1a over UTF-8 names or concatenated little-endian words.
// Compute them locally without a runtime label service.
fn label(bytes: impl Iterator<Item = u8>) -> u64 {
    bytes.fold(0xcbf29ce484222325, |h, byte| {
        (h ^ u64::from(byte)).wrapping_mul(0x100000001b3)
    })
}
pub fn label_from_name(name: &str) -> u64 {
    label(name.bytes())
}
pub fn combine_labels(labels: &[u64]) -> u64 {
    label(labels.iter().flat_map(|x| x.to_le_bytes()))
}

/// Extended interval used by the native arbitrary-precision protocol.
pub fn big_integers(lo: IBig, hi: IBig) -> impl Generator<IBig> {
    struct Bounds(IBig, IBig);
    impl Generator<IBig> for Bounds {
        fn do_draw(&self, tc: &TestCase) -> IBig {
            if let (Ok(low), Ok(high)) = (i128::try_from(&self.0), i128::try_from(&self.1)) {
                return tc.integer(low, high).into();
            }
            if let (Ok(low), Ok(high)) = (u128::try_from(&self.0), u128::try_from(&self.1)) {
                return tc
                    .draw(integers::<u128>().min_value(low).max_value(high))
                    .into();
            }
            tc.big_integer(self.0.clone(), self.1.clone())
        }
    }
    assert!(lo <= hi, "invalid integer interval");
    Bounds(lo, hi)
}
