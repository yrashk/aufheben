//! Native adaptation of selected hegeldev/hegel Rust frontend modules.
//! See LICENSE for attribution. The local engine owns each draw and reproduction.
#![cfg_attr(doctest, doc = include_str!("../README.md"))]
pub mod generators;
mod runner;
mod test_case;
pub use engine::{Choice, IBig, Phase, Settings, test};
pub use runner::Hegel;
pub use test_case::TestCase;

pub fn hegel(f: impl FnMut(TestCase)) {
    Hegel::new(f).run()
}
