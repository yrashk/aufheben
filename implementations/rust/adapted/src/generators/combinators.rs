// Adapted from hegeldev/hegel d5c3c738, frontends/rust. MIT, see LICENSE.
use super::{Generator, TestCase, integers, label_from_name};
use std::borrow::Cow;

/// Generator that picks from a fixed list of values. Created by [`sampled_from()`].
pub struct SampledFromGenerator<'a, T: Clone> {
    elements: Cow<'a, [T]>,
    label: u64,
}

impl<'a, T: Clone + Send + Sync + 'a> Generator<T> for SampledFromGenerator<'a, T> {
    fn label(&self) -> u64 {
        self.label
    }

    fn do_draw(&self, tc: &TestCase) -> T {
        let indices = integers::<usize>()
            .min_value(0)
            .max_value(self.elements.len() - 1);
        let index = indices.do_draw(tc);
        self.elements[index].clone()
    }
}

/// Pick from a fixed list of values.
///
/// Accepts anything convertible into `Cow<[T]>`, including:
/// - `Vec<T>` (consumed without re-allocation)
/// - `&[T]` where `T: Clone` (borrowed, zero allocation)
/// - `&Vec<T>` or `&[T; N]` (via coercion to `&[T]`)
///
/// Panics if `elements` is empty.
pub fn sampled_from<'a, T, S>(elements: S) -> SampledFromGenerator<'a, T>
where
    T: Clone + Send + Sync,
    S: Into<Cow<'a, [T]>>,
{
    let elements = elements.into();
    if elements.is_empty() {
        panic!("Collection passed to sampled_from cannot be empty");
    }
    SampledFromGenerator {
        elements,
        label: label_from_name(std::any::type_name::<SampledFromGenerator<'a, T>>()),
    }
}

/// Optionally draw a value, with equal probability of either variant.
pub struct OptionalGenerator<G, T> {
    inner: G,
    label: u64,
    _phantom: std::marker::PhantomData<fn(T)>,
}
impl<T, G: Generator<T>> Generator<Option<T>> for OptionalGenerator<G, T> {
    fn label(&self) -> u64 {
        self.label
    }
    fn do_draw(&self, tc: &TestCase) -> Option<T> {
        tc.draw(super::booleans())
            .then(|| tc.draw_silent(&self.inner))
    }
}
pub fn optional<T, G: Generator<T>>(inner: G) -> OptionalGenerator<G, T> {
    OptionalGenerator {
        label: super::combine_labels(&[label_from_name("hegel.optional"), inner.label()]),
        inner,
        _phantom: std::marker::PhantomData,
    }
}
