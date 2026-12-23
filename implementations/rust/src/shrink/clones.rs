//! Minimize the leaves of a nested tape, retaining its structural probes.
//! Probe order is observable even when the proposed prefix is too short.
use super::{Minimize, rank, search};
use crate::{Choice, IBig, Value};
use std::collections::HashMap;

type Evaluate<'a> = dyn FnMut(&[Value], bool) -> bool + 'a;
type Probe<'a> = dyn FnMut(Vec<Value>, usize, bool) -> bool + 'a;
type Point = [i128; 2];

fn chain(depth: usize, mut xs: Vec<Value>) -> Vec<Value> {
    for _ in 0..depth {
        xs = vec![Value::Clone(xs)];
    }
    xs
}

struct Integer {
    low: IBig,
    high: IBig,
    value: IBig,
}
impl Integer {
    fn read(c: &Choice) -> Option<Self> {
        let (low, high, value) = match c {
            Choice::Integer { lo, hi, value } => ((*lo).into(), (*hi).into(), (*value).into()),
            Choice::BigInteger { lo, hi, value } => (lo.clone(), hi.clone(), value.clone()),
            _ => return None,
        };
        Some(Self { low, high, value })
    }
    fn center(&self) -> IBig {
        IBig::ZERO.clamp(self.low.clone(), self.high.clone())
    }
    fn child(c: &Choice) -> Option<Self> {
        let Choice::Clone { value, .. } = c else {
            return None;
        };
        let [item] = value.as_slice() else {
            return None;
        };
        Self::read(item)
    }
}

pub(crate) fn reduce(nodes: &[Choice], evaluate: &mut Evaluate) -> Option<Vec<Value>> {
    if let [left, right] = nodes {
        let data = [Integer::child(left)?, Integer::child(right)?];
        return siblings(data, evaluate);
    }
    let mut leaf = nodes;
    let mut depth = 0;
    while let [Choice::Clone { value, .. }] = leaf {
        depth += 1;
        leaf = value;
    }
    if depth == 0 || !(1..=2).contains(&leaf.len()) {
        return None;
    }
    let data = leaf.iter().map(Integer::read).collect::<Option<Vec<_>>>()?;
    let mut probe = |xs, level, eligible| evaluate(&chain(level, xs), eligible);
    let mut reducer = Leaf::new(&data, depth, &mut probe)?;
    reducer.visit(0);
    Some(chain(depth, reducer.encode()))
}

struct Leaf<'a> {
    depth: usize,
    count: usize,
    index: usize,
    origin: IBig,
    reflected: bool,
    low: i128,
    upper: Point,
    best: Point,
    checkpoint: Point,
    changed: [bool; 2],
    seen: HashMap<Point, bool>,
    probe: &'a mut Probe<'a>,
}

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Reduce,
    ProbeOnly,
    Inspect,
    Continue,
}
use Mode::*;

#[derive(Clone, Copy)]
enum Pass {
    Remove(usize),
    Empty(usize),
    Descend(usize),
    Zero,
    Sign,
    Binary,
    Bisect,
    Individual,
    Shorten,
    Mutate,
    Groups,
    Trivial,
    Reorder,
    Deletions,
    Zeros,
    Signs,
    Offset,
    Transfer,
    Together,
    Bump,
}
use Pass::*;

impl<'a> Leaf<'a> {
    fn new(data: &[Integer], depth: usize, probe: &'a mut Probe<'a>) -> Option<Self> {
        // Distances fit the native reducer even for a narrow interval
        // around an arbitrarily large offset.
        let first = &data[0];
        let origin = first.center();
        let reflected = first.high < IBig::ZERO;
        let distance = |x: &IBig| {
            let delta = if reflected { &origin - x } else { x - &origin };
            i128::try_from(delta)
                .ok()
                .filter(|x| x.unsigned_abs() <= u64::MAX as u128)
        };
        let low = if reflected { 0 } else { distance(&first.low)? };
        let mut upper = [0; 2];
        let mut best = [0; 2];
        for (i, field) in data.iter().enumerate() {
            if field.low != first.low || (field.high != first.high && field.low != IBig::ZERO) {
                return None;
            }
            upper[i] = distance(if reflected { &field.low } else { &field.high })?;
            best[i] = distance(&field.value)?;
        }
        Some(Self {
            depth,
            origin,
            reflected,
            count: data.len(),
            index: 0,
            low,
            upper,
            best,
            checkpoint: best,
            changed: [false; 2],
            seen: HashMap::from([(best, true)]),
            probe,
        })
    }
    fn restore(&self, x: i128) -> Value {
        Value::Number(&self.origin + IBig::from(if self.reflected { -x } else { x }))
    }
    fn encode(&self) -> Vec<Value> {
        self.best[..self.count]
            .iter()
            .map(|&v| self.restore(v))
            .collect()
    }
    fn attempt(&mut self, xs: Point, mode: Mode) -> bool {
        if (0..self.count).any(|i| !(self.low..=self.upper[i]).contains(&xs[i])) {
            return false;
        }
        let lower = xs.map(rank) < self.best.map(rank);
        if !lower && mode == Reduce {
            return false;
        }
        let eligible = lower && mode != Inspect;
        // Partial continuations follow the generator again. Only complete
        // points are reusable across visits to the same leaf.
        if mode == Continue || !self.seen.contains_key(&xs) {
            let values = xs[..self.count].iter().map(|&v| self.restore(v)).collect();
            let failed = (self.probe)(values, self.depth, eligible);
            self.seen.insert(xs, failed);
        }
        if eligible && self.seen[&xs] {
            self.best = xs;
            for i in 0..self.count {
                self.changed[i] |= self.best[i] != self.checkpoint[i];
            }
            return true;
        }
        false
    }
    fn put(&mut self, i: usize, x: i128, mode: Mode) -> bool {
        if x == self.best[i] {
            return true;
        }
        let mut xs = self.best;
        xs[i] = x;
        self.attempt(xs, mode)
    }
    fn position(&self, x: i128) -> i128 {
        let paired = (-self.low).min(self.upper[0]);
        if x.abs() <= paired {
            rank(x)
        } else {
            x.abs() + paired
        }
    }
    fn at(&self, j: i128) -> i128 {
        let paired = (-self.low).min(self.upper[0]);
        if j <= 2 * paired {
            if j % 2 == 1 { j / 2 + 1 } else { -j / 2 }
        } else if self.upper[0] > -self.low || self.low == 0 {
            j - paired
        } else {
            paired - j
        }
    }
    fn neighbor(&mut self, i: usize, delta: i128, anchor: i128) {
        let j = self.position(anchor) + delta;
        if (0..=self.upper[i] - self.low).contains(&j) {
            self.put(i, self.at(j), ProbeOnly);
        }
    }
    fn offset(&mut self) {
        if self.changed != [true; 2] || self.best.contains(&0) {
            return;
        }
        let base = self.best;
        let limit = base[0].abs().min(base[1].abs());
        for factor in [1, -1] {
            if factor < 0 && self.low >= 0 {
                break;
            }
            search(|k| {
                k <= limit && self.attempt(base.map(|x| factor * (x - x.signum() * k)), Reduce)
            });
        }
        self.changed = [false; 2];
        self.checkpoint = self.best;
    }
    fn bisect(&mut self) {
        if self.reflected {
            return;
        }
        for i in 0..self.count {
            let (mut a, mut b) = (0, self.best[i]);
            while b - a > 1 {
                let mid = a + (b - a) / 2;
                if self.put(i, mid, Reduce) {
                    b = mid;
                } else {
                    a = mid;
                }
            }
        }
    }
    fn groups(&mut self) {
        if self.best[0] != self.best[1] || self.best[0] == 0 {
            return;
        }
        self.attempt([0; 2], Reduce);
        let x = self.best[0];
        let sign = if x < 0 { -1 } else { 1 };
        search(|k| k < 128 && self.attempt([sign * (x.abs() >> k); 2], Reduce));
        for step in [2, 1] {
            if self.best[0] != 0 {
                search(|k| self.attempt([self.best[0] - sign * k * step; 2], Reduce));
            }
        }
    }
    fn transfer(&mut self) {
        let [x, y] = self.best;
        if x == 0 || self.attempt([0, x + y], Reduce) {
            return;
        }
        let (mut left, mut right) = (0, x.abs());
        while right - left > 1 {
            let mid = left + (right - left) / 2;
            let v = mid * x.signum();
            if self.attempt([v, x + y - v], Reduce) {
                right = mid;
            } else {
                left = mid;
            }
        }
    }
    fn bump(&mut self) {
        let [x, y] = self.best;
        let j = self.position(x);
        if j == 0 {
            return;
        }
        if x < 0 {
            self.attempt([-x, -y], Reduce);
        }
        let limit = self.upper[1] - self.low;
        for v in [0, self.at(j - 1)]
            .into_iter()
            .take(if j == 1 { 1 } else { 2 })
        {
            self.attempt([v, y], Reduce);
            self.attempt([v, 0], Reduce);
            if [1, 2, 4].into_iter().any(|d| {
                let k = self.position(y) + d;
                k <= limit && self.attempt([v, self.at(k)], Reduce)
            }) {
                continue;
            }
            for k in [1, 2, 4, 8, 16, 32, 64, 128] {
                if k > limit {
                    break;
                }
                self.attempt([v, self.at(k - 1)], Reduce);
                self.attempt([v, self.at(k)], Reduce);
            }
            self.attempt([v, self.at(limit)], Reduce);
        }
    }
    fn pass(&mut self, p: Pass) {
        let [x, y] = self.best;
        match p {
            Remove(level) => {
                if level > 0 {
                    // Delete the singleton, then each of the eight chunk widths.
                    for _ in 0..9 {
                        (self.probe)(vec![], level, false);
                    }
                }
            }
            Empty(level) => {
                (self.probe)(vec![], level, false);
            }
            Descend(level) => self.visit(level),
            Zero => {
                self.put(0, 0, Reduce);
            }
            Sign => {
                if x < 0 {
                    self.put(0, -x, Reduce);
                }
            }
            Binary => {
                for i in 0..self.count {
                    self.index = i;
                    self.minimize();
                }
            }
            Bisect => self.bisect(),
            Individual => {
                self.bisect();
                let x = self.best[0];
                if x != 0 {
                    self.put(0, x - x.signum(), Inspect);
                }
            }
            Shorten => {
                for i in 0..self.count {
                    self.neighbor(i, 1, self.best[i]);
                    self.put(i, self.at(self.upper[i] - self.low), ProbeOnly);
                }
            }
            Mutate => {
                for (i, anchor) in self.best.into_iter().take(self.count).enumerate() {
                    for k in 1..=5 {
                        self.neighbor(i, k, anchor);
                        self.neighbor(i, -k, anchor);
                    }
                }
            }
            Groups => self.groups(),
            Trivial => {
                for i in 0..2 {
                    self.put(i, 0, Reduce);
                }
            }
            Reorder => {
                if rank(y) < rank(x) {
                    if x <= self.upper[1] {
                        self.attempt([y, x], Reduce);
                    } else {
                        for _ in 0..2 {
                            if self.attempt([y, 1.min(self.upper[1])], Continue) {
                                break;
                            }
                        }
                    }
                }
            }
            Deletions => {
                let hi = self.upper[0];
                let mut cut = |v: Option<i128>| {
                    let fields = v
                        .map(|d| self.restore(if d > hi { 1.min(hi) } else { d }))
                        .into_iter()
                        .collect();
                    (self.probe)(fields, self.depth, false);
                };
                cut(None);
                cut(Some(y));
                cut(Some(x));
                for width in (1..=8).rev() {
                    cut((width == 1).then_some(y));
                }
            }
            Zeros => {
                self.attempt([0; 2], Reduce);
                self.stable(Trivial);
            }
            Signs => {
                for i in 0..2 {
                    self.put(i, 0, Reduce);
                    if self.best[i] < 0 {
                        self.put(i, -self.best[i], Reduce);
                    }
                }
            }
            Offset => self.offset(),
            Transfer => self.transfer(),
            Together => search(|k| {
                k <= x.abs() && self.attempt([x - x.signum() * k, y - x.signum() * k], Reduce)
            }),
            Bump => self.bump(),
        }
    }
    fn stable(&mut self, p: Pass) {
        loop {
            let before = self.best;
            self.pass(p);
            if self.best == before {
                break;
            }
        }
    }
    fn visit(&mut self, level: usize) {
        let mut passes = if level < self.depth {
            vec![Remove(level), Empty(level + 1), Descend(level + 1)]
        } else if self.count == 1 {
            vec![
                Zero,
                Remove(level),
                Sign,
                Binary,
                Bisect,
                Individual,
                Shorten,
                Mutate,
            ]
        } else {
            vec![
                Groups, Trivial, Reorder, Deletions, Zeros, Signs, Binary, Bisect, Offset,
                Transfer, Together, Bump, Shorten, Mutate,
            ]
        };
        // Promote productive passes without changing their relative order.
        loop {
            let (mut improved, idle): (Vec<_>, Vec<_>) = passes.into_iter().partition(|&p| {
                let before = self.best;
                if matches!(
                    p,
                    Descend(_) | Groups | Trivial | Binary | Bisect | Transfer
                ) {
                    self.stable(p);
                } else {
                    self.pass(p);
                }
                self.best != before
            });
            if improved.is_empty() {
                break;
            }
            improved.extend(idle);
            passes = improved;
        }
    }
}
impl Minimize for Leaf<'_> {
    fn current(&self) -> i128 {
        self.best[self.index]
    }
    fn magnitude(&mut self, x: i128) -> bool {
        if self.put(self.index, x, Reduce) || (x > 0 && self.put(self.index, -x, Reduce)) {
            self.offset();
            true
        } else {
            false
        }
    }
    fn prefix(&mut self, x: i128) -> bool {
        self.put(self.index, x, Reduce)
    }
}

fn siblings(data: [Integer; 2], evaluate: &mut Evaluate) -> Option<Vec<Value>> {
    fn child(n: &IBig) -> Value {
        Value::Clone(vec![Value::Number(n.clone())])
    }
    fn records(xs: &[IBig; 2]) -> Vec<Value> {
        xs.iter().map(child).collect()
    }
    let mut best = data.each_ref().map(|f| f.value.clone());
    let mut seen = HashMap::from([(best.clone(), true)]);
    let structural =
        |xs: &[IBig; 2], first: bool, seen: &HashMap<[IBig; 2], bool>, evaluate: &mut Evaluate| {
            let [a, b] = xs;
            let f = &data[0];
            let donor = if first && (b < &f.low || b > &f.high) {
                let d = f.center();
                if *b == data[1].center() {
                    d
                } else if d < f.high {
                    d + IBig::ONE
                } else {
                    (d - IBig::ONE).max(f.low.clone())
                }
            } else {
                b.clone()
            };
            if !seen.keys().any(|pair| pair[0] == donor) {
                for _ in 0..2 {
                    evaluate(&[child(b)], false);
                }
            }
            let empty = Value::Clone(vec![]);
            if a == b {
                evaluate(&[empty.clone(), empty.clone()], false);
            }
            evaluate(&[empty.clone(), empty.clone()], false);
            evaluate(&[empty.clone(), child(b)], false);
            evaluate(&[child(a), empty], false);
        };
    structural(&best, true, &seen, evaluate);
    let initial = best.clone();
    let mut descend = |best: &mut [IBig; 2]| -> Option<()> {
        for i in 0..2 {
            let mut probe = |fields: Vec<Value>, _, eligible| {
                let Some(Value::Number(x)) = fields.first() else {
                    let mut tape = records(best);
                    tape[i] = Value::Clone(vec![]);
                    return evaluate(&tape, false);
                };
                let mut xs = best.clone();
                xs[i] = x.clone();
                *seen
                    .entry(xs.clone())
                    .or_insert_with(|| evaluate(&records(&xs), eligible))
            };
            let field = Integer {
                low: data[i].low.clone(),
                high: data[i].high.clone(),
                value: best[i].clone(),
            };
            let mut leaf = Leaf::new(&[field], 1, &mut probe)?;
            leaf.visit(1);
            let Value::Number(x) = leaf.encode().remove(0) else {
                unreachable!()
            };
            best[i] = x;
        }
        Some(())
    };
    loop {
        let before = best.clone();
        descend(&mut best)?;
        if before == best {
            break;
        }
    }
    if initial != best {
        descend(&mut best)?;
        structural(&best, false, &seen, evaluate);
    }
    Some(records(&best))
}
