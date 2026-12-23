// Adapted from hegeldev/hegel d5c3c738, frontends/rust. MIT, see LICENSE.
use crate::{Settings, TestCase};

pub struct Hegel<F> {
    test_fn: F,
    settings: Settings,
    reproduce_failures: Vec<String>,
}

impl<F> Hegel<F>
where
    F: FnMut(TestCase),
{
    /// Create a new test builder with default settings.
    pub fn new(test_fn: F) -> Self {
        Self {
            test_fn,
            settings: Settings::new(),
            reproduce_failures: Vec::new(),
        }
    }

    /// Override the default settings.
    pub fn settings(mut self, settings: Settings) -> Self {
        self.settings = settings;
        self
    }

    pub fn reproduce_failure(mut self, blob: impl Into<String>) -> Self {
        self.reproduce_failures.push(blob.into());
        self
    }

    pub fn run(mut self) {
        assert!(
            self.reproduce_failures.len() <= 1,
            "only one replay is supported"
        );
        let runner =
            engine::Hegel::new(|tc| (self.test_fn)(TestCase(std::borrow::Cow::Borrowed(&tc))))
                .settings(self.settings);
        if let Some(blob) = self.reproduce_failures.pop() {
            runner.reproduce_failure(blob).run()
        } else {
            runner.run()
        }
    }
}
