//! Independent implementations of a subset of the Rust Hegel API.
mod addresses;
mod blob;
mod collections;
mod counted;
mod floats;
use collections::{Copies, Groups, Interrupted};
pub mod generators;
mod shrink;
mod sized;
mod stream;
mod tree;
use blob::Value;
pub use dashu_int::IBig;
use generators::Generator;
pub use hegel_macros::test;
use std::{
    panic::{AssertUnwindSafe, catch_unwind, resume_unwind},
    sync::{Arc, Mutex, MutexGuard},
};
use stream::Stream;

#[derive(Debug, Clone)]
pub enum Choice {
    Clone {
        value: Vec<Choice>,
        spans: Vec<(&'static str, usize, usize, bool)>,
    },
    Float {
        lo: f64,
        hi: f64,
        snm: f64,
        allow_nan: bool,
        allow_infinity: bool,
        value: f64,
    },
    Bytes {
        lo: usize,
        hi: usize,
        value: Vec<u8>,
    },
    Text {
        lo: usize,
        hi: usize,
        ranges: Vec<(u32, u32)>,
        value: String,
    },
    Boolean {
        p: f64,
        value: bool,
        forced: bool,
    },
    BigInteger {
        lo: IBig,
        hi: IBig,
        value: IBig,
    },
    Integer {
        lo: i128,
        hi: i128,
        value: i128,
    },
}
impl Choice {
    fn value(&self) -> Value {
        match *self {
            Self::Clone { ref value, .. } => Value::Clone(value.iter().map(Self::value).collect()),
            Self::Float { value, .. } => Value::Float(value.to_bits()),
            Self::Bytes { ref value, .. } => Value::Bytes(value.clone()),
            Self::Text { ref value, .. } => Value::Text(value.clone()),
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
    depth: usize,
    children: Vec<(usize, Arc<Handle>)>,
    spans: Vec<(&'static str, usize, usize, bool)>,
    groups: Groups,
    phase: Phase,
    eligible: bool,
    rng: Option<Stream>,
    replay: Option<Vec<Value>>,
    nodes: Vec<Choice>,
    counted: Option<(usize, bool)>,
    vector: Option<(usize, usize, f64)>,
}
impl State {
    fn snapshot(&self) -> Vec<Choice> {
        let mut nodes = self.nodes.clone();
        for (slot, child) in &self.children {
            let s = child.lock();
            nodes[*slot] = Choice::Clone {
                value: s.snapshot(),
                spans: s.spans.clone(),
            };
        }
        nodes
    }
    // The portable observation labels are those of the pinned direct
    // draw and primitive generator. Interrupted draws close an empty span.
    fn primitive(&mut self, integer: bool) {
        if self.depth == 0 {
            return;
        }
        let start = self.nodes.len();
        let missing = self.phase != Phase::Generate
            && self.replay.as_ref().is_some_and(|xs| start >= xs.len());
        let labels = if integer {
            ["12151622342271564127", "4292566895643532246"]
        } else {
            ["11831254163728645249", "14264759746430117512"]
        };
        self.spans
            .extend(labels.map(|label| (label, start, start + usize::from(!missing), false)));
    }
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

struct Handle(Mutex<State>);
impl Handle {
    fn lock(&self) -> MutexGuard<'_, State> {
        // An interrupted probe unwinds through a locked handle. Its completed
        // prefix must remain observable by the enclosing callback.
        self.0.lock().unwrap_or_else(|err| err.into_inner())
    }
}

pub struct TestCase(Arc<Handle>);

/// Reserve a nested tape at the current position. Each child has a distinct
/// stream and lock, so independent handles can be driven by scoped threads.
impl Clone for TestCase {
    fn clone(&self) -> Self {
        let mut parent = self.0.lock();
        assert!(parent.depth < 100, "clone depth");
        let tape = match parent.next() {
            None => None,
            Some(Value::Clone(xs)) => Some(xs),
            _ => resume_unwind(Box::new(Interrupted)),
        };
        let child = Self::new(parent.rng.as_mut().map(Stream::child), tape);
        {
            let mut s = child.0.lock();
            s.depth = parent.depth + 1;
            s.phase = parent.phase;
            s.eligible = parent.eligible;
        }
        let index = parent.nodes.len();
        parent.nodes.push(Choice::Clone {
            value: vec![],
            spans: vec![],
        });
        parent.children.push((index, Arc::clone(&child.0)));
        child
    }
}
struct Rejected;
impl TestCase {
    fn new(rng: Option<Stream>, replay: Option<Vec<Value>>) -> Self {
        Self(Arc::new(Handle(Mutex::new(State {
            depth: 0,
            children: vec![],
            spans: vec![],
            groups: Groups::default(),
            phase: if replay.is_some() {
                Phase::Final
            } else {
                Phase::Generate
            },
            eligible: false,
            rng,
            replay,
            nodes: vec![],
            vector: None,
            counted: None,
        }))))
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
        self.0.lock().phase
    }
    pub fn eligible(&self) -> bool {
        self.0.lock().eligible
    }
    pub fn choices(&self) -> Vec<Choice> {
        self.0.lock().snapshot()
    }
    pub fn failure_blob(&self) -> String {
        blob::encode(&self.choices().iter().map(Choice::value).collect::<Vec<_>>())
    }
    fn more(&self, p: f64, n: usize, min: usize, max: usize) -> bool {
        let mut s = self.0.lock();
        let forced = n < min || n >= max;
        // Explicit replay reconstructs forced markers. Shrink trials still
        // need s.next() to interrupt a truncated candidate.
        let record = if forced && s.phase == Phase::Final { None } else { s.next() };
        let value = match record {
            Some(Value::Flag(b)) if !forced || b == (n < max) => b,
            Some(_) if s.phase == Phase::Generate => n < max,
            Some(_) => panic!("incompatible continuation"),
            None if forced => n < max,
            None => s.rng.as_mut().is_some_and(|r| r.coin(p)),
        };
        s.nodes.push(Choice::Boolean { p, value, forced });
        value
    }
    fn flag(&self, p: f64) -> bool {
        self.span("raw.bool", || self.raw_flag(p))
    }
    fn raw_flag(&self, p: f64) -> bool {
        assert!((0.0..=1.0).contains(&p), "invalid probability");
        let mut s = self.0.lock();
        s.primitive(false);
        let value = match s.next() {
            Some(Value::Flag(b)) if (p > 0. && p < 1.) || b == (p == 1.) => b,
            Some(_) if s.phase == Phase::Generate => p != 0.,
            Some(_) => panic!("incompatible boolean"),
            None if p == 0. || p == 1. => p == 1.,
            None => s
                .rng
                .as_mut()
                .is_some_and(|r| r.word() < (p * 18446744073709551616.) as u64),
        };
        s.nodes.push(Choice::Boolean {
            p,
            value,
            forced: p == 0. || p == 1.,
        });
        value
    }
    /// Decode an arbitrary-width integer from an explicit failure tape.
    pub fn replay_integer(&self, lo: IBig, hi: IBig) -> IBig {
        let s = self.0.lock();
        assert!(
            s.phase == Phase::Final && s.rng.is_none(),
            "requires a replay"
        );
        drop(s);
        self.big_integer(lo, hi)
    }

    /// Draw or consume one choice without narrowing either endpoint.
    pub fn big_integer(&self, lo: IBig, hi: IBig) -> IBig {
        self.span("raw.int", || self.raw_big_integer(lo, hi, false))
    }
    /// Draw a wide choice whose bounds depend on earlier draws. When a
    /// generation copy changes those bounds, repair to the simplest value.
    /// Explicit failure replay still rejects an out-of-range saved choice.
    pub fn dependent_big_integer(&self, lo: IBig, hi: IBig) -> IBig {
        self.span("raw.int", || self.raw_big_integer(lo, hi, true))
    }
    fn raw_big_integer(&self, lo: IBig, hi: IBig, dependent: bool) -> IBig {
        assert!(lo <= hi, "invalid integer interval");
        let mut s = self.0.lock();
        s.primitive(true);
        let value = match s.next() {
            Some(Value::Number(n)) if lo <= n && n <= hi => n,
            Some(_) if s.phase == Phase::Generate => {
                let zero = IBig::ZERO;
                let x = (&zero).clamp(&lo, &hi);
                if dependent {
                    x.clone()
                } else if x < &hi {
                    x + IBig::ONE
                } else if x > &lo {
                    x - IBig::ONE
                } else {
                    x.clone()
                }
            }
            Some(_) => panic!("incompatible integer"),
            None => match &mut s.rng {
                Some(r) => r.big_integer(&lo, &hi),
                None => (&IBig::ZERO).clamp(&lo, &hi).clone(),
            },
        };
        s.nodes.push(Choice::BigInteger {
            lo,
            hi,
            value: value.clone(),
        });
        value
    }
    pub fn integer(&self, lo: i128, hi: i128) -> i128 {
        self.span("raw.int", || self.raw_integer(lo, hi, false))
    }
    /// Repair copied choices against a later interval derived from earlier draws.
    pub fn dependent_integer(&self, lo: i128, hi: i128) -> i128 {
        self.span("raw.int", || self.raw_integer(lo, hi, true))
    }
    fn raw_integer(&self, lo: i128, hi: i128, dependent: bool) -> i128 {
        assert!(
            lo <= hi
                && lo >= i64::MIN as i128
                && hi <= u64::MAX as i128
                && hi - lo <= u64::MAX as i128,
            "invalid integer interval"
        );
        let mut s = self.0.lock();
        s.primitive(true);
        let value = match s.next() {
            Some(Value::Number(n)) if n >= IBig::from(lo) && n <= IBig::from(hi) => {
                i128::try_from(n).unwrap()
            }
            Some(_) if s.phase == Phase::Generate => {
                let center = 0i128.clamp(lo, hi);
                if dependent {
                    center
                } else if center < hi {
                    center + 1
                } else {
                    (center - 1).max(lo)
                }
            }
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
    shrink_clones: bool,
    shrink_counted: bool,
    unit_total: bool,
    seed: Option<u64>,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            cases: 100,
            suppress_filter: false,
            shrink_clones: true,
            shrink_counted: true,
            unit_total: false,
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
    /// Disable child-stream shrinking to capture the first generated failure.
    pub fn shrink_clones(mut self, enabled: bool) -> Self {
        self.shrink_clones = enabled;
        self
    }
    /// Keep the original counted packet when the property first fails.
    pub fn shrink_counted(mut self, enabled: bool) -> Self {
        self.shrink_counted = enabled;
        self
    }
    /// Require a positive first reading when reducing a positive packet total.
    pub fn unit_total(mut self, enabled: bool) -> Self {
        self.unit_total = enabled;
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
                Err(e) if !e.is::<Rejected>() && !e.is::<Interrupted>() => resume_unwind(e),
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
        let mut copies = Copies::default();
        while valid < self.settings.cases {
            let prefix = copies.propose(&mut root);
            let mutated = prefix.is_some();
            let rng = (valid + rejected > 0 || self.settings.cases == 1).then(|| root.spawn());
            let case = TestCase::new(rng, prefix);
            case.0.lock().phase = Phase::Generate;
            let state = case.0.clone();
            let result = catch_unwind(AssertUnwindSafe(|| (self.body)(case)));
            {
                let mut s = state.lock();
                if !s.children.is_empty() {
                    s.nodes = s.snapshot();
                }
            }
            let counted = state.lock().counted;
            let vector = state.lock().vector;
            let variable = vector.is_some_and(|(a, b, _)| a != b);
            let integers: Vec<_> = state
                .lock()
                .nodes
                .iter()
                .filter_map(|node| match node {
                    Choice::Integer { value, .. } => Some(*value),
                    _ => None,
                })
                .collect();
            let mut bounds = Vec::with_capacity(integers.len());
            let integer_group = {
                let s = state.lock();
                let stride = if variable { 2 } else { 1 };
                s.nodes.len() == integers.len() * stride + usize::from(variable)
                    && s.nodes.iter().enumerate().all(|(i, node)| match node {
                        Choice::Boolean { .. } => variable && i % 2 == 0,
                        Choice::Integer { lo, hi, .. } => {
                            bounds.push((*lo, *hi));
                            !variable || i % 2 == 1
                        }
                        _ => false,
                    })
            };
            let homogeneous = integer_group && bounds.windows(2).all(|pair| pair[0] == pair[1]);
            copies.record(&mut state.lock(), !mutated && result.is_ok() && valid >= 9);
            match result {
                Ok(()) if state.lock().nodes.is_empty() => break,
                Ok(()) => valid += 1,
                Err(e) if e.is::<Rejected>() || e.is::<Interrupted>() => {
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
                    if !state.lock().children.is_empty() {
                        let nodes = state.lock().nodes.clone();
                        let original: Vec<_> = nodes.iter().map(Choice::value).collect();
                        let mut replay = |xs: &[Value], phase, eligible| {
                            let tc = TestCase::new(None, Some(xs.to_vec()));
                            tc.0.lock().phase = phase;
                            tc.0.lock().eligible = eligible;
                            let handle = tc.0.clone();
                            let payload =
                                catch_unwind(AssertUnwindSafe(|| (self.body)(tc))).err()?;
                            if payload.is::<Interrupted>() || payload.is::<Rejected>() {
                                return None;
                            }
                            let actual = handle.lock().snapshot();
                            actual
                                .iter()
                                .map(Choice::value)
                                .eq(xs.iter().cloned())
                                .then_some(payload)
                        };
                        let reduce = self.settings.shrink_clones;
                        for _ in 0..if reduce { 5 } else { 4 } {
                            replay(&original, Phase::Unreported, false)
                                .expect("unstable clone failure");
                        }
                        let best = if reduce {
                            shrink::clones::reduce(&nodes, &mut |xs, eligible| {
                                replay(xs, Phase::Shrink, eligible).is_some()
                            })
                            .unwrap_or(original)
                        } else {
                            original
                        };
                        resume_unwind(
                            replay(&best, Phase::Final, false).expect("unstable clone failure"),
                        );
                    }
                    // Translate wide one-sided intervals without moving them
                    // across zero. Reflection and the coarse pass depend on sign.
                    let mut offset = IBig::ZERO;
                    let (lo, hi, initial) = match state.lock().nodes[..] {
                        [
                            Choice::BigInteger {
                                ref lo,
                                ref hi,
                                ref value,
                            },
                        ] => {
                            if *lo > IBig::ZERO {
                                offset = lo - IBig::ONE;
                            }
                            if *hi < IBig::ZERO {
                                offset = hi + IBig::ONE;
                            }
                            let distance = |x: &IBig| {
                                i128::try_from(x - &offset)
                                    .ok()
                                    .filter(|v| v.unsigned_abs() <= u64::MAX as u128)
                            };
                            match (distance(lo), distance(hi), distance(value)) {
                                (Some(a), Some(b), Some(x)) => (a, b, vec![x]),
                                _ => resume_unwind(e),
                            }
                        }
                        [Choice::Integer { lo: 0, hi, value }, ..]
                            if counted.is_some()
                                && integer_group
                                && integers.len() == value as usize + 1 =>
                        {
                            (0, hi, integers)
                        }
                        _ if counted.is_some() => resume_unwind(e),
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
                        [
                            Choice::Boolean { .. },
                            Choice::Integer { lo: 0, hi, .. },
                            ..,
                        ] if homogeneous && variable => (0, hi, integers),
                        _ => resume_unwind(e),
                    };
                    let mut replay = |xs: &[Value], phase, eligible| {
                        let tape = if offset == IBig::ZERO {
                            xs.to_vec()
                        } else {
                            let [Value::Number(x)] = xs else {
                                unreachable!()
                            };
                            vec![Value::Number(x + &offset)]
                        };
                        let tc = TestCase::new(None, Some(tape));
                        tc.0.lock().phase = phase;
                        tc.0.lock().eligible = eligible;
                        let state = tc.0.clone();
                        let result = catch_unwind(AssertUnwindSafe(|| (self.body)(tc)));
                        match result {
                            Err(payload)
                                if !payload.is::<Rejected>()
                                    && !payload.is::<Interrupted>()
                                    && state.lock().nodes.len() == xs.len() =>
                            {
                                Some(payload)
                            }
                            _ => None,
                        }
                    };
                    let confirm_only = counted.is_some() && !self.settings.shrink_counted;
                    for _ in 0..if confirm_only { 4 } else { 5 } {
                        assert!(
                            replay(&shrink::tape(&initial, variable), Phase::Unreported, false)
                                .is_some(),
                            "unstable failure"
                        );
                    }
                    let best = if confirm_only {
                        initial
                    } else if let Some(config) = counted {
                        counted::reduce(&mut root, config, &initial, self.settings.unit_total, |xs, eligible| {
                            replay(&shrink::tape(xs, false), Phase::Shrink, eligible).is_some()
                        })
                    } else if variable {
                        let (min, max, p) = vector.unwrap();
                        shrink::list(&mut root, min, max, p, hi, initial, |xs, eligible| {
                            replay(xs, Phase::Shrink, eligible).is_some()
                        })
                    } else if initial.len() == 1 {
                        vec![shrink::integer(lo, hi, initial[0], |n, eligible| {
                            let coarse = lo == 0 && initial[0] <= 10 && n == 0;
                            replay(
                                &shrink::tape(&[n], false),
                                Phase::Shrink,
                                eligible && !coarse,
                            )
                            .is_some()
                        })]
                    } else {
                        shrink::pair(hi, [initial[0], initial[1]], |xs, eligible| {
                            replay(&shrink::tape(xs, false), Phase::Shrink, eligible).is_some()
                        })
                        .to_vec()
                    };
                    resume_unwind(
                        replay(&shrink::tape(&best, variable), Phase::Final, false)
                            .expect("unstable failure"),
                    )
                }
            }
            if state.lock().nodes.is_empty() {
                break;
            }
        }
    }
}
