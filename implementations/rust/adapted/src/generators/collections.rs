// Adapted from hegeldev/hegel d5c3c738, frontends/rust. MIT, see LICENSE.
use super::{Generator, TestCase, combine_labels, label_from_name};
use std::{marker::PhantomData, sync::LazyLock};
static VEC_LABEL: LazyLock<u64> = LazyLock::new(|| label_from_name("hegel.vec"));
/// Generator for `Vec<T>`. Created by [`vecs()`].
pub struct VecGenerator<G, T> {
    pub(crate) elements: G,
    pub(crate) min_size: usize,
    pub(crate) max_size: Option<usize>,
    pub(crate) label: u64,
    pub(crate) _phantom: PhantomData<fn(T)>,
}

impl<G, T> VecGenerator<G, T> {
    /// Set the minimum number of elements.
    pub fn min_size(mut self, min_size: usize) -> Self {
        self.min_size = min_size;
        self
    }

    /// Set the maximum number of elements.
    pub fn max_size(mut self, max_size: usize) -> Self {
        self.max_size = Some(max_size);
        self
    }
}

pub fn vecs<T, G: Generator<T>>(elements: G) -> VecGenerator<G, T> {
    VecGenerator {
        label: combine_labels(&[*VEC_LABEL, elements.label()]),
        elements,
        min_size: 0,
        max_size: None,
        _phantom: PhantomData,
    }
}

struct Element<'a, G>(&'a G);

impl<T, G: Generator<T>> engine::generators::Generator<T> for Element<'_, G> {
    fn do_draw(&self, tc: &engine::TestCase) -> T {
        TestCase(std::borrow::Cow::Borrowed(tc)).draw_silent(self.0)
    }
}

impl<T, G: Generator<T>> Generator<Vec<T>> for VecGenerator<G, T> {
    fn label(&self) -> u64 {
        self.label
    }
    fn do_draw(&self, tc: &TestCase) -> Vec<T> {
        let maximum = self.max_size.expect("requires an explicit maximum");
        let generator = engine::generators::vecs(Element(&self.elements))
            .min_size(self.min_size)
            .max_size(maximum);
        tc.0.draw(generator)
    }
}
