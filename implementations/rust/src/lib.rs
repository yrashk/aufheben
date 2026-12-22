//! Independent implementations of a subset of the Rust Hegel API.
mod blob;
pub mod generators;
mod shrink;
mod stream;
use blob::Value;
use dashu_int::IBig;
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
    BigInteger { lo: IBig, hi: IBig, value: IBig },
    Integer { lo: i128, hi: i128, value: i128 },
}
impl Choice {
    fn value(&self) -> Value {
        match *self {
            Self::Boolean { value, .. } => Value::Flag(value),
            Self::Integer { value, .. } => Value::Number(value.into()),
            Self::BigInteger { ref value, .. } => Value::Number(value.clone()),
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    Generate,
    Unreported,
    Shrink,
    Final,
}

struct State {
    phase: Phase,
    eligible: bool,
    rng: Option<Stream>,
    replay: Option<Vec<Value>>,
    nodes: Vec<Choice>,
}
impl State {
    fn next(&self) -> Option<Value> {
        if self.phase == Phase::Shrink
            && self
                .replay
                .as_ref()
                .is_some_and(|xs| self.nodes.len() >= xs.len())
        {
            resume_unwind(Box::new(Rejected));
        }
        if self.phase == Phase::Generate {
            return self
                .replay
                .as_ref()
                .and_then(|xs| xs.get(self.nodes.len()).cloned());
        }
        self.replay.as_ref().map(|xs| {
            xs.get(self.nodes.len())
                .expect("missing replay choice")
                .clone()
        })
    }
}

pub struct TestCase(Rc<RefCell<State>>);
struct Rejected;
impl TestCase {
    fn new(rng: Option<Stream>, replay: Option<Vec<Value>>) -> Self {
        Self(Rc::new(RefCell::new(State {
            phase: if replay.is_some() {
                Phase::Final
            } else {
                Phase::Generate
            },
            eligible: false,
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
    pub fn phase(&self) -> Phase {
        self.0.borrow().phase
    }
    pub fn eligible(&self) -> bool {
        self.0.borrow().eligible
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
    /// Decode an arbitrary-width integer from an explicit failure tape.
    pub fn replay_integer(&self, lo: IBig, hi: IBig) -> IBig {
        let mut s = self.0.borrow_mut();
        assert!(
            s.phase == Phase::Final && s.rng.is_none(),
            "requires a replay"
        );
        let value = match s.next() {
            Some(Value::Number(n)) if lo <= n && n <= hi => n,
            _ => panic!("incompatible integer"),
        };
        s.nodes.push(Choice::BigInteger {
            lo,
            hi,
            value: value.clone(),
        });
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
            Some(Value::Number(n)) => i128::try_from(n)
                .ok()
                .filter(|v| (lo..=hi).contains(v))
                .expect("incompatible integer"),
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
    suppress_filter: bool,
    seed: Option<u64>,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            cases: 100,
            suppress_filter: false,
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
    pub fn suppress_filter(mut self, suppress: bool) -> Self {
        self.suppress_filter = suppress;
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
            let case = TestCase::new(None, Some(tape));
            // An interesting outcome can consume a strict prefix of a v1 tape.
            let result = catch_unwind(AssertUnwindSafe(|| (self.body)(case)));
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
        let mut seen = std::collections::HashSet::new();
        let mut pending: Option<([i128; 2], usize)> = None;
        while valid < self.settings.cases {
            let mut prefix = None;
            while let Some(([a, b], remaining)) = pending.take() {
                if remaining == 0 {
                    break;
                }
                pending = Some(([a, b], remaining - 1));
                // Select a group and two different spans, then copy one
                // span over the other. Even singleton selections consume
                // a random word, and cached mutations do not spawn a case.
                root.word();
                root.word();
                root.word();
                let value = if root.word() >> 63 != 0 { a } else { b };
                if !seen.contains(&[value, value]) {
                    prefix = Some(vec![Value::Number(value.into()); 2]);
                    break;
                }
            }
            let mutated = prefix.is_some();
            let rng = (valid + rejected > 0 || self.settings.cases == 1).then(|| root.spawn());
            let case = TestCase::new(rng, prefix);
            case.0.borrow_mut().phase = Phase::Generate;
            let state = case.0.clone();
            let result = catch_unwind(AssertUnwindSafe(|| (self.body)(case)));
            if let [
                Choice::Integer {
                    lo: 0,
                    hi,
                    value: a,
                },
                Choice::Integer {
                    lo: 0,
                    hi: h,
                    value: b,
                },
            ] = state.borrow().nodes[..]
            {
                if hi == h {
                    seen.insert([a, b]);
                    if !mutated && result.is_ok() && valid >= 9 {
                        pending = Some(([a, b], 5));
                    }
                }
            }
            match result {
                Ok(()) => valid += 1,
                Err(e) if e.is::<Rejected>() => {
                    rejected += 1;
                    assert!(
                        self.settings.suppress_filter || valid >= 10 || rejected < 50,
                        "filter_too_much"
                    );
                    if rejected > 458 + 100 * valid {
                        assert!(valid > 0, "unsatisfiable");
                        break;
                    }
                }
                Err(e) => {
                    let (lo, hi, initial) = match state.borrow().nodes[..] {
                        [Choice::Integer { lo, hi, value }] => (lo, hi, vec![value]),
                        [
                            Choice::Integer {
                                lo: 0,
                                hi,
                                value: a,
                            },
                            Choice::Integer {
                                lo: 0,
                                hi: h,
                                value: b,
                            },
                        ] if h == hi => (0, hi, vec![a, b]),
                        _ => resume_unwind(e),
                    };
                    let mut replay = |xs: &[i128], phase, eligible| {
                        let tc = TestCase::new(
                            None,
                            Some(
                                xs.iter()
                                    .copied()
                                    .map(|v| Value::Number(v.into()))
                                    .collect(),
                            ),
                        );
                        tc.0.borrow_mut().phase = phase;
                        tc.0.borrow_mut().eligible = eligible;
                        let state = tc.0.clone();
                        let result = catch_unwind(AssertUnwindSafe(|| (self.body)(tc)));
                        match result {
                            Err(payload)
                                if !payload.is::<Rejected>()
                                    && state.borrow().nodes.len() == xs.len() =>
                            {
                                Some(payload)
                            }
                            _ => None,
                        }
                    };
                    for _ in 0..5 {
                        assert!(
                            replay(&initial, Phase::Unreported, false).is_some(),
                            "unstable failure"
                        );
                    }
                    let best = if initial.len() == 1 {
                        vec![shrink::integer(lo, hi, initial[0], |n, eligible| {
                            replay(&[n], Phase::Shrink, eligible).is_some()
                        })]
                    } else {
                        shrink::pair(hi, [initial[0], initial[1]], |xs, eligible| {
                            replay(xs, Phase::Shrink, eligible).is_some()
                        })
                        .to_vec()
                    };
                    resume_unwind(replay(&best, Phase::Final, false).expect("unstable failure"))
                }
            }
            if state.borrow().nodes.is_empty() {
                break;
            }
        }
    }
}
