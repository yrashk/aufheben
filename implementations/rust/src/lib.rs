//! Independent implementations of a subset of the Rust Hegel API.
mod blob;
pub mod generators;
mod stream;
use blob::Value;
use generators::Generator;
pub use hegel_macros::test;
use std::{
    cell::RefCell,
    panic::{AssertUnwindSafe, catch_unwind, resume_unwind},
    rc::Rc,
};
use stream::Stream;

#[derive(Debug, Clone)]
pub enum Choice {
    Boolean { p: f64, value: bool },
    Integer { lo: i128, hi: i128, value: i128 },
}
impl Choice {
    fn value(&self) -> Value {
        match *self {
            Self::Boolean { value, .. } => Value::Flag(value),
            Self::Integer { value, .. } => Value::Number(value),
        }
    }
}

struct State {
    rng: Option<Stream>,
    replay: Option<Vec<Value>>,
    nodes: Vec<Choice>,
}
impl State {
    fn next(&self) -> Option<Value> {
        self.replay
            .as_ref()
            .map(|xs| *xs.get(self.nodes.len()).expect("missing replay choice"))
    }
}

pub struct TestCase(Rc<RefCell<State>>);
struct Rejected;
impl TestCase {
    fn new(rng: Option<Stream>, replay: Option<Vec<Value>>) -> Self {
        Self(Rc::new(RefCell::new(State {
            rng,
            replay,
            nodes: vec![],
        })))
    }
    pub fn draw<T>(&self, g: impl Generator<T>) -> T {
        g.do_draw(self)
    }
    pub fn draw_silent<T>(&self, g: impl Generator<T>) -> T {
        self.draw(g)
    }
    pub fn assume(&self, condition: bool) {
        if !condition {
            resume_unwind(Box::new(Rejected))
        }
    }
    pub fn choices(&self) -> Vec<Choice> {
        self.0.borrow().nodes.clone()
    }
    pub fn failure_blob(&self) -> String {
        blob::encode(
            &self
                .0
                .borrow()
                .nodes
                .iter()
                .map(Choice::value)
                .collect::<Vec<_>>(),
        )
    }
    fn flag(&self, p: f64) -> bool {
        assert!((0.0..=1.0).contains(&p), "invalid probability");
        let mut s = self.0.borrow_mut();
        let value = match s.next() {
            Some(Value::Flag(b)) if (p > 0. && p < 1.) || b == (p == 1.) => b,
            Some(_) => panic!("incompatible boolean"),
            None if p == 0. || p == 1. => p == 1.,
            None => s
                .rng
                .as_mut()
                .is_some_and(|r| r.word() < (p * 18446744073709551616.) as u64),
        };
        s.nodes.push(Choice::Boolean { p, value });
        value
    }
    pub fn integer(&self, lo: i128, hi: i128) -> i128 {
        assert!(
            lo <= hi
                && lo >= i64::MIN as i128
                && hi <= u64::MAX as i128
                && hi - lo <= u64::MAX as i128,
            "invalid integer interval"
        );
        let mut s = self.0.borrow_mut();
        let value = match s.next() {
            Some(Value::Number(n)) if (lo..=hi).contains(&n) => n,
            Some(_) => panic!("incompatible integer"),
            None => s
                .rng
                .as_mut()
                .map_or(0i128.clamp(lo, hi), |r| r.integer(lo, hi)),
        };
        s.nodes.push(Choice::Integer { lo, hi, value });
        value
    }
}

#[derive(Clone)]
pub struct Settings {
    cases: u64,
    seed: Option<u64>,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            cases: 100,
            seed: None,
        }
    }
}
impl Settings {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn test_cases(mut self, n: u64) -> Self {
        assert!(n > 0);
        self.cases = n;
        self
    }
    pub fn seed(mut self, seed: Option<u64>) -> Self {
        self.seed = seed;
        self
    }
}

pub struct Hegel<F> {
    body: F,
    settings: Settings,
    replay: Option<String>,
}
pub fn hegel(f: impl FnMut(TestCase)) {
    Hegel::new(f).run()
}
impl<F: FnMut(TestCase)> Hegel<F> {
    pub fn new(body: F) -> Self {
        Self {
            body,
            settings: Settings::new(),
            replay: None,
        }
    }
    pub fn settings(mut self, s: Settings) -> Self {
        self.settings = s;
        self
    }
    pub fn reproduce_failure(mut self, blob: impl Into<String>) -> Self {
        assert!(self.replay.is_none(), "only one replay is supported");
        self.replay = Some(blob.into());
        self
    }
    pub fn run(mut self) {
        if let Some(encoded) = self.replay {
            let tape = blob::decode(&encoded).expect("invalid reproduction blob");
            let n = tape.len();
            let case = TestCase::new(None, Some(tape));
            let state = case.0.clone();
            let result = catch_unwind(AssertUnwindSafe(|| (self.body)(case)));
            assert_eq!(state.borrow().nodes.len(), n, "unused replay choices");
            match result {
                Err(e) if !e.is::<Rejected>() => resume_unwind(e),
                _ => panic!("failure did not reproduce"),
            }
        }
        let seed = self.settings.seed.unwrap_or_else(|| {
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos() as u64
        });
        let mut root = Stream::new(seed);
        let (mut valid, mut rejected) = (0, 0);
        while valid < self.settings.cases {
            let rng = (valid + rejected > 0 || self.settings.cases == 1).then(|| root.spawn());
            let case = TestCase::new(rng, None);
            let state = case.0.clone();
            match catch_unwind(AssertUnwindSafe(|| (self.body)(case))) {
                Ok(()) => valid += 1,
                Err(e) if e.is::<Rejected>() => {
                    rejected += 1;
                    assert!(valid >= 10 || rejected < 50, "filter_too_much");
                    if rejected > 458 + 100 * valid {
                        break;
                    }
                }
                Err(e) => resume_unwind(e),
            }
            if state.borrow().nodes.is_empty() {
                break;
            }
        }
    }
}
