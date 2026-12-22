use crate::TestCase;
pub trait Generator<T> {
    fn do_draw(&self, tc: &TestCase) -> T;
    fn map<U, F: Fn(T) -> U>(self, f: F) -> impl Generator<U>
    where
        Self: Sized,
    {
        Map {
            g: self,
            f,
            t: std::marker::PhantomData,
        }
    }
}
struct Map<G, F, T> {
    g: G,
    f: F,
    t: std::marker::PhantomData<T>,
}
impl<T, U, G: Generator<T>, F: Fn(T) -> U> Generator<U> for Map<G, F, T> {
    fn do_draw(&self, tc: &TestCase) -> U {
        (self.f)(tc.draw(&self.g))
    }
}
impl<T, G: Generator<T>> Generator<T> for &G {
    fn do_draw(&self, tc: &TestCase) -> T {
        (*self).do_draw(tc)
    }
}
pub struct BoolGenerator(f64);
pub fn booleans() -> BoolGenerator {
    BoolGenerator(0.5)
}
pub fn weighted_booleans(p: f64) -> BoolGenerator {
    BoolGenerator(p)
}
impl Generator<bool> for BoolGenerator {
    fn do_draw(&self, tc: &TestCase) -> bool {
        tc.flag(self.0)
    }
}

pub trait Integer: Copy + TryFrom<i128> {
    const MIN: Self;
    const MAX: Self;
    fn widen(self) -> i128;
}
macro_rules! ints{($($t:ty),*)=>{$(impl Integer for $t {
 const MIN:Self=Self::MIN;
 const MAX:Self=Self::MAX;
 fn widen(self)->i128{self as i128}
})*}}
ints!(u8, u16, u32, u64, usize, i8, i16, i32, i64, isize);
pub struct IntegerGenerator<T> {
    lo: T,
    hi: T,
}
pub fn integers<T: Integer>() -> IntegerGenerator<T> {
    IntegerGenerator {
        lo: T::MIN,
        hi: T::MAX,
    }
}
impl<T> IntegerGenerator<T> {
    pub fn min_value(mut self, x: T) -> Self {
        self.lo = x;
        self
    }
    pub fn max_value(mut self, x: T) -> Self {
        self.hi = x;
        self
    }
}
impl<T: Integer> Generator<T> for IntegerGenerator<T> {
    fn do_draw(&self, tc: &TestCase) -> T {
        T::try_from(tc.integer(self.lo.widen(), self.hi.widen()))
            .ok()
            .unwrap()
    }
}

/// Bounded vectors with an explicit maximum.
pub struct VecGenerator<G, T> {
    elements: G,
    min: usize,
    max: Option<usize>,
    item: std::marker::PhantomData<T>,
}
pub fn vecs<T, G: Generator<T>>(elements: G) -> VecGenerator<G, T> {
    VecGenerator {
        elements,
        min: 0,
        max: None,
        item: std::marker::PhantomData,
    }
}
impl<G, T> VecGenerator<G, T> {
    pub fn min_size(mut self, n: usize) -> Self {
        self.min = n;
        self
    }
    pub fn max_size(mut self, n: usize) -> Self {
        self.max = Some(n);
        self
    }
}
impl<T, G: Generator<T>> Generator<Vec<T>> for VecGenerator<G, T> {
    fn do_draw(&self, tc: &TestCase) -> Vec<T> {
        let max = self.max.expect("requires an explicit maximum");
        assert!(self.min <= max, "inverted size bounds");
        let p = 1. - 1. / (2. + (self.min.max(5) as f64).min((max - self.min) as f64 / 2.));
        let mut xs = Vec::new();
        let outer = tc.0.borrow().nodes.is_empty();
        while if max == self.min {
            xs.len() < max
        } else {
            tc.more(p, xs.len(), self.min, max)
        } {
            xs.push(tc.draw(&self.elements));
        }
        if outer {
            tc.0.borrow_mut().vector = Some((self.min, max, p));
        }
        xs
    }
}

/// Inclusive arbitrary-precision interval, using the native integer stream.
pub fn big_integers(lo: crate::IBig, hi: crate::IBig) -> impl Generator<crate::IBig> {
    struct Bounds(crate::IBig, crate::IBig);
    impl Generator<crate::IBig> for Bounds {
        fn do_draw(&self, tc: &TestCase) -> crate::IBig {
            tc.big_integer(self.0.clone(), self.1.clone())
        }
    }
    assert!(lo <= hi, "invalid integer interval");
    Bounds(lo, hi)
}
