// Native adaptation of the integer leaf and sibling schedules in
// implementations/rust/src/shrink/clones.rs. Coordinates are measured
// relative to the signed projection of zero with a checked u32 radius.
use super::vector::{search, Minimize};
use super::{Big, Json, Value};
use std::collections::HashMap;

fn rank(x: i64) -> i64 {
    aufheben::wide_rank(x.unsigned_abs() as u32, x > 0) as i64
}

type Evaluate<'a> = dyn FnMut(&[Value], bool) -> bool + 'a;
type Probe<'a> = dyn FnMut(Vec<Value>, usize, bool) -> bool + 'a;
type Point = [i64; 2];

fn chain(depth: usize, mut xs: Vec<Value>) -> Vec<Value> {
    for _ in 0..depth {
        xs = vec![Value::Child(xs)];
    }
    xs
}

struct Integer {
    low: Big,
    high: Big,
    value: Big,
}
impl Integer {
    fn center(&self) -> Big {
        Big::default().clamp(self.low.clone(), self.high.clone())
    }
}

pub(super) fn reduce(p: &Json, initial: &[Value], evaluate: &mut Evaluate) -> Option<Vec<Value>> {
    // Select bounds by owner, not by callback position. Siblings may
    // draw in reverse order, while a leaf may draw twice in one child.
    let mut bounds = Vec::new();
    for step in p.get("steps")?.array()? {
        let args = step.array()?;
        match args.first()?.text()? {
            "clone" => continue,
            "int" => {}
            _ => return None,
        }
        let owner = args.get(1)?.number()?.parse::<usize>().ok()?;
        let (lo, hi) = if args.len() == 2 {
            (Big::get(p, "lo")?, Big::get(p, "hi")?)
        } else {
            (Big::parse(args.get(2)?)?, Big::parse(args.get(3)?)?)
        };
        if lo > hi {
            return None;
        }
        bounds.push((owner, lo, hi));
    }
    if bounds.is_empty() || bounds.len() > 2 {
        return None;
    }
    if initial.len() == 2 && bounds[0].0 == 2 && bounds.len() == 2 {
        bounds.swap(0, 1);
    }
    let field = |n: usize, value: &Value| -> Option<Integer> {
        let (_, low, high) = bounds[n].clone();
        let value = Big::read(value)?;
        if value < low || value > high {
            return None;
        }
        Some(Integer { low, high, value })
    };
    if let [Value::Child(left), Value::Child(right)] = initial {
        if bounds.len() != 2
            || left.len() != 1
            || right.len() != 1
            || bounds[0].0 != 1
            || bounds[1].0 != 2
        {
            return None;
        }
        return siblings([field(0, &left[0])?, field(1, &right[0])?], evaluate);
    }
    let mut depth = 0;
    let mut leaf = initial;
    while let [Value::Child(nodes)] = leaf {
        depth += 1;
        leaf = nodes;
    }
    if depth == 0 || leaf.len() != bounds.len() || depth > 32 {
        return None;
    }
    let mut data = Vec::new();
    for (i, x) in leaf.iter().enumerate() {
        data.push(field(i, x)?);
    }
    let mut probe = |xs, level, eligible| evaluate(&chain(level, xs), eligible);
    let mut reducer = Leaf::new(&data, depth, &mut probe)?;
    reducer.visit(0);
    Some(chain(depth, reducer.encode()))
}

struct Leaf<'a> {
    depth: usize,
    count: usize,
    index: usize,
    origin: Big,
    reflected: bool,
    low: i64,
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
        let first = &data[0];
        let origin = first.center();
        let reflected = first.high < Big::default();
        let distance = |x: &Big| {
            let delta = if reflected {
                origin.distance(x)?
            } else {
                x.distance(&origin)?
            };
            if delta.unsigned_abs() > u32::MAX as u64 {
                None
            } else {
                Some(delta)
            }
        };
        let low = if reflected { 0 } else { distance(&first.low)? };
        let mut upper = [0; 2];
        let mut best = [0; 2];
        for (i, field) in data.iter().enumerate() {
            if field.low != first.low || (field.high != first.high && field.low != Big::default()) {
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
    fn restore(&self, x: i64) -> Value {
        self.origin
            .plus(&Big::from(if self.reflected { -x } else { x } as i128))
            .value()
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
        let [a, b] = xs.map(rank);
        let [x, y] = self.best.map(rank);
        let lower = aufheben::pair_precedes(a as u64, b as u64, x as u64, y as u64);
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
    fn put(&mut self, i: usize, x: i64, mode: Mode) -> bool {
        if x == self.best[i] {
            return true;
        }
        let mut xs = self.best;
        xs[i] = x;
        self.attempt(xs, mode)
    }
    fn position(&self, x: i64) -> i64 {
        let paired = (-self.low).min(self.upper[0]);
        if x.abs() <= paired {
            rank(x)
        } else {
            x.abs() + paired
        }
    }
    fn at(&self, j: i64) -> i64 {
        let paired = (-self.low).min(self.upper[0]);
        if j <= 2 * paired {
            if j % 2 == 1 {
                j / 2 + 1
            } else {
                -j / 2
            }
        } else if self.upper[0] > -self.low || self.low == 0 {
            j - paired
        } else {
            paired - j
        }
    }
    fn neighbor(&mut self, i: usize, delta: i64, anchor: i64) {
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
        search(|k| k < 64 && self.attempt([sign * (x.abs() >> k); 2], Reduce));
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
                let mut cut = |v: Option<i64>| {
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
            let priorities: Vec<_> = passes
                .iter()
                .map(|&p| {
                    let before = self.best;
                    if matches!(
                        p,
                        Descend(_) | Groups | Trivial | Binary | Bisect | Transfer
                    ) {
                        self.stable(p);
                    } else {
                        self.pass(p);
                    }
                    if self.best != before {
                        1
                    } else {
                        2
                    }
                })
                .collect();
            if !super::schedule::promote(&mut passes, &priorities) {
                break;
            }
        }
    }
}
impl Minimize for Leaf<'_> {
    fn current(&self) -> i64 {
        self.best[self.index]
    }
    fn magnitude(&mut self, x: i64) -> bool {
        if self.put(self.index, x, Reduce) || (x > 0 && self.put(self.index, -x, Reduce)) {
            self.offset();
            true
        } else {
            false
        }
    }
    fn prefix(&mut self, x: i64) -> bool {
        self.put(self.index, x, Reduce)
    }
}

fn siblings(data: [Integer; 2], evaluate: &mut Evaluate) -> Option<Vec<Value>> {
    fn child(n: &Big) -> Value {
        Value::Child(vec![n.value()])
    }
    fn records(xs: &[Big; 2]) -> Vec<Value> {
        xs.iter().map(child).collect()
    }
    let mut best = data.each_ref().map(|f| f.value.clone());
    let mut seen = HashMap::from([(best.clone(), true)]);
    let structural =
        |xs: &[Big; 2], first: bool, seen: &HashMap<[Big; 2], bool>, evaluate: &mut Evaluate| {
            let [a, b] = xs;
            let f = &data[0];
            let donor = if first && (b < &f.low || b > &f.high) {
                let d = f.center();
                if *b == data[1].center() {
                    d
                } else if d < f.high {
                    d.plus(&Big::from(1))
                } else {
                    d.minus(&Big::from(1)).max(f.low.clone())
                }
            } else {
                b.clone()
            };
            if !seen.keys().any(|pair| pair[0] == donor) {
                for _ in 0..2 {
                    evaluate(&[child(b)], false);
                }
            }
            let empty = Value::Child(vec![]);
            if a == b {
                evaluate(&[empty.clone(), empty.clone()], false);
            }
            evaluate(&[empty.clone(), empty.clone()], false);
            evaluate(&[empty.clone(), child(b)], false);
            evaluate(&[child(a), empty], false);
        };
    structural(&best, true, &seen, evaluate);
    let initial = best.clone();
    let mut descend = |best: &mut [Big; 2]| -> Option<()> {
        for i in 0..2 {
            let mut probe = |fields: Vec<Value>, _, eligible| {
                let Some(x) = fields.first().and_then(Big::read) else {
                    let mut tape = records(best);
                    tape[i] = Value::Child(vec![]);
                    return evaluate(&tape, false);
                };
                let mut xs = best.clone();
                xs[i] = x;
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
            let x = Big::read(&leaf.encode().remove(0))?;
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

// The compatibility harness omits zlib decoding.
#[cfg(not(feature = "compat"))]
#[test]
fn wide_sibling_cancellation_replays() {
    use super::{blob, generate, json, replay, verify};
    let p=json::parse(r#"{"kind":"streams","lo":0,"hi":1,"steps":[["clone",0],["clone",0],["int",2,["integer","-340282366920938463463374607431768211459"],["integer","-340282366920938463463374607431768211456"]],["int",1,["integer","340282366920938463463374607431768211456"],["integer","340282366920938463463374607431768211459"]]],"shrink":true,"fail_at":0,"fail_through":0}"#).unwrap();
    let run = json::parse(&generate(&p, 5, 4).unwrap()).unwrap();
    let tape = run
        .get("result")
        .unwrap()
        .get("blob")
        .unwrap()
        .text()
        .unwrap();
    let result = json::parse(&replay(&p, blob::decode(tape).unwrap()).unwrap()).unwrap();
    assert!(verify::same(
        result.get("event").unwrap(),
        run.get("trace").unwrap().array().unwrap().last().unwrap()
    ));
}
