// Adapted from hegeldev/hegel d5c3c738, frontends/rust. MIT, see LICENSE.
use super::{TestCase, combine_labels, label_from_name};
use std::{
    marker::PhantomData,
    sync::{Arc, LazyLock},
};
static MAP_LABEL: LazyLock<u64> = LazyLock::new(|| label_from_name("hegel.map"));
static FLAT_MAP_LABEL: LazyLock<u64> = LazyLock::new(|| label_from_name("hegel.flat_map"));

pub trait Generator<T> {
    /// Produce a value.
    #[doc(hidden)]
    fn do_draw(&self, tc: &TestCase) -> T;

    fn label(&self) -> u64 {
        label_from_name(std::any::type_name::<Self>())
    }

    fn map<U, F>(self, f: F) -> Mapped<T, U, F, Self>
    where
        Self: Sized,
        F: Fn(T) -> U + Send + Sync,
    {
        Mapped {
            label: combine_labels(&[*MAP_LABEL, self.label()]),
            source: self,
            f: Arc::new(f),
            _phantom: PhantomData,
        }
    }

    fn flat_map<U, G, F>(self, f: F) -> FlatMapped<T, U, G, F, Self>
    where
        Self: Sized,
        G: Generator<U>,
        F: Fn(T) -> G + Send + Sync,
    {
        FlatMapped {
            label: combine_labels(&[*FLAT_MAP_LABEL, self.label()]),
            source: self,
            f,
            _phantom: PhantomData,
        }
    }
}
impl<T, G: Generator<T> + ?Sized> Generator<T> for &G {
    fn label(&self) -> u64 {
        (*self).label()
    }

    fn do_draw(&self, tc: &TestCase) -> T {
        (*self).do_draw(tc)
    }
}

/// Result of [`Generator::map`].
pub struct Mapped<T, U, F, G> {
    source: G,
    f: Arc<F>,
    label: u64,
    _phantom: PhantomData<fn(T) -> U>,
}

impl<T, U, F, G> Generator<U> for Mapped<T, U, F, G>
where
    G: Generator<T>,
    F: Fn(T) -> U + Send + Sync,
{
    fn label(&self) -> u64 {
        self.label
    }

    fn do_draw(&self, tc: &TestCase) -> U {
        (self.f)(tc.draw_silent(&self.source))
    }
}

/// Result of [`Generator::flat_map`].
pub struct FlatMapped<T, U, G2, F, G1> {
    source: G1,
    f: F,
    label: u64,
    _phantom: PhantomData<fn(T) -> (U, G2)>,
}

impl<T, U, G2, F, G1> FlatMapped<T, U, G2, F, G1>
where
    G1: Generator<T>,
    F: Fn(T) -> G2 + Send + Sync,
{
    /// The one flat-map body both draw paths run; only how the derived
    /// generator is drawn (silently or printing) is injected.
    fn draw_flat_mapped(&self, tc: &TestCase, draw_next: impl FnOnce(G2, &TestCase) -> U) -> U {
        let intermediate = tc.draw_silent(&self.source);
        let next_gen = (self.f)(intermediate);
        draw_next(next_gen, tc)
    }
}

impl<T, U, G2, F, G1> Generator<U> for FlatMapped<T, U, G2, F, G1>
where
    G1: Generator<T>,
    G2: Generator<U>,
    F: Fn(T) -> G2 + Send + Sync,
{
    fn label(&self) -> u64 {
        self.label
    }

    fn do_draw(&self, tc: &TestCase) -> U {
        self.draw_flat_mapped(tc, |next_gen, tc| tc.draw_silent(next_gen))
    }
}
