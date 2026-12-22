//! Generation, retry and span-copy operations for composite values.
use super::{Choice, Phase, State, Stream, TestCase, Value};
use std::{collections::HashSet, hash::Hash, panic::resume_unwind};

type Span = (usize, usize);
#[derive(Default)]
pub(crate) struct Groups(Vec<(String, Vec<Span>)>);
impl Groups {
    fn start(&mut self, label: &str) -> usize {
        if let Some(i) = self.0.iter().position(|(key, _)| key == label) {
            return i;
        }
        self.0.push((label.into(), vec![]));
        self.0.len() - 1
    }
    fn finish(&mut self, i: usize, span: Span) {
        self.0[i].1.push(span)
    }
}

#[derive(Default)]
pub(crate) struct Copies {
    groups: Vec<Vec<Span>>,
    nodes: Vec<Choice>,
    values: Vec<Value>,
    remaining: usize,
    seen: HashSet<Vec<Value>>,
}

fn compatible(a: &Choice, b: &Choice) -> bool {
    match (a, b) {
        (Choice::Boolean { p, .. }, Choice::Boolean { p: q, .. }) => p == q,
        (Choice::Integer { lo, hi, .. }, Choice::Integer { lo: a, hi: b, .. }) => {
            lo == a && hi == b
        }
        (Choice::BigInteger { lo, hi, .. }, Choice::BigInteger { lo: a, hi: b, .. }) => {
            lo == a && hi == b
        }
        _ => false,
    }
}

impl Copies {
    pub(super) fn record(&mut self, s: &mut State, source: bool) {
        let values: Vec<_> = s.nodes.iter().map(Choice::value).collect();
        if source {
            self.groups.clear();
            for (_, mut ranges) in s.groups.0.drain(..) {
                ranges.sort_unstable();
                ranges.dedup();
                if ranges.len() > 1 {
                    self.groups.push(ranges);
                }
            }
            self.remaining = if self.groups.is_empty() { 0 } else { 5 };
            self.nodes.clone_from(&s.nodes);
            self.values.clone_from(&values);
        }
        self.seen.insert(values);
    }
    pub(super) fn propose(&mut self, root: &mut Stream) -> Option<Vec<Value>> {
        while self.remaining > 0 {
            self.remaining -= 1;
            let spans = &self.groups[root.index(self.groups.len())];
            let i = root.index(spans.len());
            let j = root.index(spans.len() - 1);
            let j = j + usize::from(j >= i);
            let (a, b) = spans[i.min(j)];
            let (c, d) = spans[i.max(j)];
            if a == b || c == d || !compatible(&self.nodes[a], &self.nodes[c]) {
                continue;
            }
            let xs = &self.values;
            let candidate = if d <= b {
                [&xs[..c], &xs[a..]].concat()
            } else {
                let donor = if root.word() >> 63 != 0 {
                    &xs[a..b]
                } else {
                    &xs[c..d]
                };
                [&xs[..a], donor, &xs[b..c], donor, &xs[d..]].concat()
            };
            if !self.seen.contains(&candidate) {
                return Some(candidate);
            }
        }
        None
    }
}

pub(super) struct Interrupted;

impl TestCase {
    /// Group a sequence of primitive choices for mutation. Use the same label for
    /// repeated instances of a generator with the same structural shape.
    pub fn span<T>(&self, label: &str, draw: impl FnOnce() -> T) -> T {
        let (group, start) = {
            let mut s = self.0.borrow_mut();
            if s.phase != Phase::Generate {
                drop(s);
                return draw();
            }
            (s.groups.start(label), s.nodes.len())
        };
        let result = draw();
        let mut s = self.0.borrow_mut();
        let end = s.nodes.len();
        s.groups.finish(group, (start, end));
        result
    }

    /// Whether a caught unwind represents exhausted generation attempts.
    pub fn interrupted(&self, payload: &(dyn std::any::Any + Send)) -> bool {
        payload.is::<Interrupted>()
    }

    /// Return the first match, interrupting the case after three misses.
    pub fn filtered<T>(&self, mut draw: impl FnMut() -> T, accept: impl Fn(&T) -> bool) -> T {
        for _ in 0..3 {
            let value = self.span("attempt", &mut draw);
            if accept(&value) {
                return value;
            }
        }
        resume_unwind(Box::new(Interrupted))
    }

    /// Draw a bounded sequence, retaining rejected duplicate attempts in the tape.
    pub fn unique<T: Clone + Eq + Hash>(
        &self,
        min: usize,
        max: usize,
        mut draw: impl FnMut() -> T,
    ) -> Vec<T> {
        let p = probability(min, max);
        let mut values = vec![];
        let mut seen = HashSet::new();
        let mut retries = 0;
        loop {
            let n = values.len();
            let stop = retries > 3.max(2 * n);
            if stop && n < min {
                resume_unwind(Box::new(Interrupted))
            }
            if min == max {
                if n == max {
                    break;
                }
            } else if !self.more(p, n, min, if stop { n } else { max }) {
                break;
            }
            let x = draw();
            if seen.insert(x.clone()) {
                values.push(x)
            } else {
                retries += 1;
            }
        }
        values
    }

    /// Pick positions without replacement. Transform each pick before choosing another.
    pub fn select_map<T>(
        &self,
        size: usize,
        min: usize,
        max: usize,
        mut draw: impl FnMut(usize) -> T,
    ) -> Vec<T> {
        let max = max.min(size);
        let p = probability(min, max);
        let mut left: Vec<_> = (0..size).collect();
        let mut out = vec![];
        while !left.is_empty() {
            if min == max {
                if out.len() == max {
                    break;
                }
            } else if !self.more(p, out.len(), min, max) {
                break;
            }
            let i = self.integer(0, (left.len() - 1) as i128) as usize;
            out.push(draw(left.remove(i)));
        }
        out
    }
}

pub(crate) fn probability(min: usize, max: usize) -> f64 {
    assert!(min <= max, "inverted size bounds");
    1. - 1. / (2. + (min.max(5) as f64).min((max - min) as f64 / 2.))
}
