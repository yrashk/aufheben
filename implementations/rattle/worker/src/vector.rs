// Native Rattle adaptation of Aufheben's MIT Rust vector schedules
// (implementations/rust/src/shrink{.rs,/list.rs,/pair.rs}). All draws,
// cached probes and callback evaluation stay inside the Rattle worker.
use super::{blob, verdict, Draw, Json, Runner, Tape, Value};
use std::collections::HashMap;
enum Mode {
    Reduce,
    Probe,
    Inspect,
}
use Mode::*;

pub(super) fn search(mut attempt: impl FnMut(i64) -> bool) {
    let mut k = 1;
    while attempt(k) {
        k = if k < 5 { k + 1 } else { k * 2 };
    }
    if k > 5 {
        let mut a = k / 2;
        while k - a > 1 {
            let m = a + (k - a) / 2;
            if attempt(m) {
                a = m
            } else {
                k = m
            }
        }
    }
}

pub(super) trait Minimize {
    fn current(&self) -> i64;
    fn magnitude(&mut self, x: i64) -> bool;
    fn prefix(&mut self, x: i64) -> bool;
    fn minimize(&mut self) {
        self.magnitude(0);
        self.magnitude(1);
        let initial = self.current().abs();
        let size = i64::from(64 - initial.leading_zeros());
        search(|k| k < size && self.magnitude(initial % (1i64 << (size - k))));
        let base = self.current().abs();
        if base > 255 {
            self.magnitude(base >> (base.ilog2() - 7));
            self.magnitude(base & 255);
        }
        while self.current() != 0 {
            let before = self.current().abs();
            search(|k| k < 64 && self.magnitude(before >> k));
            for d in [3, 5, 7, 10] {
                if self.current().abs() >= d {
                    self.magnitude(self.current().abs() / d);
                }
            }
            let mut n = self.current().abs();
            for d in 2..=1000 {
                if d * d > n {
                    break;
                }
                if n % d == 0 {
                    if d > 7 {
                        self.magnitude(self.current().abs() / d);
                    }
                    while n % d == 0 {
                        n /= d;
                    }
                }
            }
            if n > 7 {
                self.magnitude(self.current().abs() / n);
            }
            for radix in [10, 2] {
                let n = self.current().abs();
                let mut power = radix;
                while power < n && n % power == 0 {
                    if (n / power) % radix != 0 {
                        self.magnitude(power);
                        break;
                    }
                    power *= radix;
                }
            }
            for step in [2, 1] {
                let base = self.current().abs();
                search(|k| k <= base / step && self.magnitude(base - step * k));
            }
            if before == self.current().abs() {
                break;
            }
        }
        let distance = self.current().abs();
        if distance > 255 {
            let width = distance.ilog2() + 1;
            let (mut keep, mut step) = (2u32, 1);
            while keep < width {
                if self.prefix(self.current().signum() * (distance >> (width - keep))) {
                    break;
                }
                if keep >= 8 && keep.is_power_of_two() {
                    step = keep / 2;
                }
                keep += step;
            }
        }
    }
}
type Pair = [i64; 2];
struct Pairs<F> {
    best: Pair,
    hi: i64,
    checkpoint: Pair,
    changed: [bool; 2],
    seen: HashMap<Pair, bool>,
    evaluate: F,
    index: usize,
    improvements: usize,
}
impl<F: FnMut(&[i64], bool) -> bool> Pairs<F> {
    fn attempt(&mut self, x: Pair, mode: Mode) -> bool {
        if self.improvements >= 500 || x.iter().any(|n| !(0..=self.hi).contains(n)) {
            return false;
        }
        if x >= self.best && matches!(mode, Reduce) {
            return false;
        }
        let eligible = aufheben::pair_precedes(
            x[0] as u64,
            x[1] as u64,
            self.best[0] as u64,
            self.best[1] as u64,
        ) && !matches!(mode, Inspect);
        let failed = *self
            .seen
            .entry(x)
            .or_insert_with(|| (self.evaluate)(&x, eligible));
        if eligible && failed {
            self.improvements += 1;
            self.best = x;
            for i in 0..2 {
                self.changed[i] |= x[i] != self.checkpoint[i];
            }
            return true;
        }
        false
    }
    fn replace(&mut self, i: usize, n: i64, mode: Mode) -> bool {
        if n == self.best[i] {
            return true;
        }
        let mut x = self.best;
        x[i] = n;
        self.attempt(x, mode)
    }
    fn lower(&mut self) {
        let [a, b] = self.best;
        search(|k| k <= a.min(b) && self.attempt([a - k, b - k], Reduce));
    }
    fn offset(&mut self) {
        if self.changed == [true, true] && self.best.iter().all(|&n| n > 0) {
            self.lower();
            self.changed = [false, false];
            self.checkpoint = self.best;
        }
    }
    fn duplicates(&mut self) {
        let [a, b] = self.best;
        if a != b || a == 0 {
            return;
        }
        self.attempt([0, 0], Reduce);
        search(|k| k < 64 && self.attempt([a >> k; 2], Reduce));
        for step in [2, 1] {
            search(|k| self.attempt([self.best[0] - step * k; 2], Reduce));
        }
    }
    fn binary(&mut self) {
        loop {
            let before = self.best;
            for i in 0..2 {
                self.index = i;
                self.minimize();
            }
            if before == self.best {
                break;
            }
        }
    }
    fn redistribute(&mut self) {
        loop {
            let [a, b] = self.best;
            if self.attempt([0, a + b], Reduce) {
                continue;
            }
            let (mut left, mut right) = (0, a);
            while right - left > 1 {
                let m = (left + right) / 2;
                if self.attempt([m, b + a - m], Reduce) {
                    right = m;
                } else {
                    left = m;
                }
            }
            if self.best == [a, b] {
                break;
            }
        }
        self.lower();
        let [a, b] = self.best;
        if a == 0 {
            return;
        }
        for v in [0, a - 1] {
            self.attempt([v, b], Reduce);
            if [1, 2, 4].iter().any(|k| self.attempt([v, b + k], Reduce)) {
                continue;
            }
            let mut k = 1;
            while k <= 128.min(self.hi) {
                self.attempt([v, k - 1], Reduce);
                self.attempt([v, k], Reduce);
                k *= 2;
            }
            self.attempt([v, self.hi], Reduce);
        }
    }
    fn run(&mut self) {
        for i in 0..2 {
            if self.best[i] <= 10 {
                self.replace(i, 0, Inspect);
            }
        }
        self.attempt([0, 0], Reduce);
        let mut early = false;
        loop {
            let original = self.best;
            if early {
                self.binary();
            }
            loop {
                let old = self.best;
                self.duplicates();
                if self.best == old {
                    break;
                }
            }
            for i in 0..2 {
                self.replace(i, 0, Reduce);
            }
            let [a, b] = self.best;
            if self.attempt([b, a], Reduce) {
                for i in 0..2 {
                    self.replace(i, 0, Reduce);
                }
            }
            // A known prefix is pruned. Unseen truncated prefixes interrupt
            // the callback and do not enter the complete-choice cache.
            let last = self.best[1];
            if self.improvements < 500 && !self.seen.keys().any(|x| x[0] == last) {
                for _ in 0..2 {
                    (self.evaluate)(&[last], false);
                }
            }
            let before = self.best;
            if !early {
                self.binary();
            }
            early = before != self.best;
            for i in 0..2 {
                let (mut left, mut right) = (0, self.best[i]);
                while right - left > 1 {
                    let m = (left + right) / 2;
                    if self.replace(i, m, Reduce) {
                        right = m;
                    } else {
                        left = m;
                    }
                }
            }
            self.offset();
            self.redistribute();
            for i in 0..2 {
                self.replace(i, self.best[i] + 1, Probe);
                self.replace(i, self.hi, Probe);
            }
            for i in 0..2 {
                for d in 1..=5 {
                    self.replace(i, self.best[i] + d, Inspect);
                    self.replace(i, self.best[i] - d, Inspect);
                }
            }
            if self.best == original {
                break;
            }
        }
    }
}
impl<F: FnMut(&[i64], bool) -> bool> Minimize for Pairs<F> {
    fn current(&self) -> i64 {
        self.best[self.index]
    }
    fn magnitude(&mut self, x: i64) -> bool {
        if !self.replace(self.index, x, Reduce) {
            return false;
        }
        self.offset();
        true
    }
    fn prefix(&mut self, x: i64) -> bool {
        self.replace(self.index, x, Reduce)
    }
}
pub(crate) fn pair(hi: i64, best: Pair, evaluate: impl FnMut(&[i64], bool) -> bool) -> Pair {
    let mut s = Pairs {
        best,
        hi,
        checkpoint: best,
        changed: [false; 2],
        seen: HashMap::from([(best, true)]),
        evaluate,
        index: 0,
        improvements: 0,
    };
    s.run();
    s.best
}
pub(crate) fn tape(xs: &[i64], variable: bool) -> Vec<Value> {
    let mut out = Vec::new();
    for &x in xs {
        if variable {
            out.push(Value::Flag(true));
        }
        out.push(Value::Int(x));
    }
    if variable {
        out.push(Value::Flag(false));
    }
    out
}

struct Lists<'a, F> {
    root: &'a mut Runner,
    min: usize,
    max: usize,
    p: f64,
    hi: i64,
    best: Vec<i64>,
    checkpoint: Vec<i64>,
    changed: Vec<bool>,
    partials: Vec<Vec<Value>>,
    seen: HashMap<Vec<i64>, bool>,
    index: usize,
    evaluate: F,
}

impl<F: FnMut(&[Value], bool) -> bool> Lists<'_, F> {
    fn attempt(&mut self, xs: Vec<i64>, mode: Mode) -> bool {
        if xs.len() < self.min {
            return false;
        }
        let better =
            aufheben::shorter_or_earlier(xs.len() as u32, self.best.len() as u32, xs < self.best);
        if !better && matches!(mode, Reduce) {
            return false;
        }
        let eligible = better && !matches!(mode, Inspect);
        let failed = *self.seen.entry(xs.clone()).or_insert_with(|| {
            if matches!(mode, Probe) {
                self.root.next_case();
            }
            (self.evaluate)(&tape(&xs, true), eligible)
        });
        if eligible && failed {
            self.best = xs;
            if self.best.len() == self.checkpoint.len() {
                for (i, x) in self.best.iter().enumerate() {
                    self.changed[i] |= *x != self.checkpoint[i];
                }
            } else {
                self.changed.fill(false);
            }
            true
        } else {
            false
        }
    }
    fn replace(&mut self, i: usize, x: i64, mode: Mode) -> bool {
        if self.best[i] == x {
            return true;
        }
        if !(0..=self.hi).contains(&x) {
            return false;
        }
        let mut xs = self.best.clone();
        xs[i] = x;
        self.attempt(xs, mode)
    }
    fn offset(&mut self) {
        let active: Vec<_> = (0..self.best.len())
            .filter(|&i| self.changed[i] && self.best[i] > 0)
            .collect();
        if active.len() < 2 {
            return;
        }
        let base = self.best.clone();
        let min = active.iter().map(|&i| base[i]).min().unwrap();
        search(|k| {
            if k > min {
                return false;
            }
            let mut xs = base.clone();
            for &i in &active {
                xs[i] -= k;
            }
            self.attempt(xs, Reduce)
        });
        self.checkpoint = self.best.clone();
        self.changed.fill(false);
    }
    fn binary(&mut self) {
        loop {
            let old = self.best.clone();
            for i in 0..self.best.len() {
                self.index = i;
                self.minimize();
            }
            if old == self.best {
                break;
            }
        }
    }
    fn delete(&mut self) {
        loop {
            let n = self.best.len();
            let mut k = 0;
            let mut previous = None;
            // Both the element and its primitive draw occupy spans.
            while k < 2 * self.best.len() {
                let mut xs = self.best.clone();
                xs.remove(k / 2);
                if xs.len() < self.min {
                    if previous != Some(k / 2) {
                        previous = Some(k / 2);
                        let mut prefix = tape(&xs, true);
                        *prefix.last_mut().unwrap() = Value::Flag(true);
                        self.interrupt(prefix);
                    }
                } else {
                    self.attempt(xs, Reduce);
                }
                k += 1;
            }
            if self.best.len() == n {
                break;
            }
        }
    }
    fn group(&mut self, places: &[usize]) {
        let lower = |s: &mut Self, x: i64| {
            if x < 0 {
                return false;
            }
            let mut xs = s.best.clone();
            for &i in places {
                xs[i] = x;
            }
            s.attempt(xs, Reduce)
        };
        lower(self, 0);
        let v = self.best[places[0]];
        search(|k| k < 64 && lower(self, v >> k));
        for step in [2, 1] {
            search(|k| {
                let candidate = self.best[places[0]] - k * step;
                lower(self, candidate)
            });
        }
    }
    fn duplicates(&mut self) {
        if self.best.len() < 2 {
            return;
        }
        self.attempt(vec![], Reduce);
        loop {
            let old = self.best.clone();
            for (i, &x) in old.iter().enumerate() {
                if x == 0 || old[..i].contains(&x) {
                    continue;
                }
                let places: Vec<_> = (i..old.len()).filter(|&j| old[j] == x).collect();
                if places.len() < 2 {
                    continue;
                }
                self.group(&places);
                if (3..=8).contains(&places.len()) {
                    for j in 0..places.len() {
                        if places.iter().any(|&k| self.best[k] != x) {
                            break;
                        }
                        let mut part = places.clone();
                        part.remove(j);
                        self.group(&part);
                    }
                }
            }
            if old == self.best {
                break;
            }
        }
    }
    fn slots(&self) -> Vec<i64> {
        let mut ts = Vec::new();
        for &x in &self.best {
            ts.extend([1, x]);
        }
        ts.push(0);
        ts
    }
    fn raw(&mut self, ts: &[i64]) {
        // A cut may move an integer into a flag slot, or vice versa.
        let mut xs = Vec::new();
        for pair in ts.chunks(2) {
            if pair[0] == 0 && xs.len() >= self.min {
                self.attempt(xs, Reduce);
                return;
            }
            if pair.len() == 2 {
                xs.push(pair[1]);
            }
        }
        let mut prefix = tape(&xs, true);
        prefix.pop();
        if ts.len() % 2 == 1 {
            prefix.push(Value::Flag(true));
        }
        self.interrupt(prefix);
    }
    fn interrupt(&mut self, prefix: Vec<Value>) {
        // A previous exhaustion only predicts strictly shorter paths.
        if self.seen.keys().any(|v| tape(v, true).starts_with(&prefix))
            || self
                .partials
                .iter()
                .any(|v| v.len() > prefix.len() && v.starts_with(&prefix))
        {
            return;
        }
        (self.evaluate)(&prefix, false);
        if !self.partials.contains(&prefix) {
            self.partials.push(prefix);
        }
    }
    fn repeat_cuts(&mut self, ts: &[i64]) {
        // Slot parity distinguishes a continuation from an integer 1.
        // Find the last value match before checking forced markers.
        let forced = |i: usize| i % 2 == 0 && (i / 2 < self.min || i / 2 == self.max);
        let mut cuts = std::collections::BTreeSet::new();
        for width in (1..=4).rev() {
            let mut last = HashMap::new();
            for (i, window) in ts.windows(width).enumerate() {
                if let Some(j) = last.insert((i % 2, window), i) {
                    if (0..width).all(|k| forced(i + k) == forced(j + k)) {
                        cuts.insert((j, i));
                    }
                }
            }
        }
        // Separate cuts may exhaust the tape at exactly the same choice.
        for (start, end) in cuts.into_iter().rev() {
            let mut current = self.slots();
            if end <= current.len() {
                current.drain(start..end);
                self.raw(&current);
            }
        }
    }
    fn chunks(&mut self) {
        if self.best.len() < 2 {
            return;
        }
        let ts = self.slots();
        let n = ts.len();
        for k in (1..=5.min(n - 1)).rev() {
            for i in 0..=n - k {
                let mut cut = ts.clone();
                cut.drain(i..i + k);
                self.raw(&cut);
            }
        }
        for k in (1..=8.min(n - 1)).rev() {
            for i in (0..n - k).rev() {
                let mut cut = ts.clone();
                cut.drain(i..i + k);
                self.raw(&cut);
                if i > 0 && cut[i - 1] > 0 {
                    cut[i - 1] -= 1;
                    self.raw(&cut);
                }
            }
        }
        self.repeat_cuts(&ts);
        let ts = self.slots();
        let mut k = ts.len();
        while k > 0 {
            let mut i = 0;
            while i + k <= ts.len() {
                if ts[i] == 0 {
                    i += 1;
                    continue;
                }
                if (0..self.min).any(|j| (i..i + k).contains(&(2 * j)))
                    || (i + k == ts.len() && self.best.len() == self.max)
                {
                    i += k;
                    continue;
                }
                let mut cleared = ts.clone();
                cleared[i..i + k].fill(0);
                self.raw(&cleared);
                i += k;
            }
            k /= 2;
        }
    }
    fn two(&mut self, i: usize, x: i64, j: usize, y: i64) -> bool {
        if y > self.hi {
            return false;
        }
        let mut xs = self.best.clone();
        xs[i] = x;
        xs[j] = y;
        self.attempt(xs, Reduce)
    }
    fn lowered(x: i64) -> impl Iterator<Item = i64> {
        (x > 0)
            .then_some(0)
            .into_iter()
            .chain((x > 1).then_some(x - 1))
    }
    // After sorting the flags, exchanging adjacent equal-kind blocks
    // can move the terminal false left by two, three or four elements.
    // The first changed integer must not make the proposed tape larger.
    fn swap_tail_blocks(&mut self) -> bool {
        let n = self.best.len();
        for width in 2..=4 {
            let Some(start) =
                aufheben::tail_swap(n as u32, self.min as u32, self.max as u32, width)
            else {
                continue;
            };
            let start = start as usize;
            let middle = start + width as usize;
            if self.best[start..middle] < self.best[middle..] {
                continue;
            }
            let mut xs = self.best[..start].to_vec();
            xs.extend_from_slice(&self.best[middle..]);
            if self.attempt(xs, Reduce) {
                return true;
            }
        }
        false
    }

    fn coordinated(&mut self) {
        let n = self.best.len();
        for i in 0..n {
            for j in i + 1..n.min(i + 4) {
                let (a, b) = (self.best[i], self.best[j]);
                search(|k| k <= a.min(b) && self.two(i, a - k, j, b - k));
            }
        }
        if n < self.max && self.attempt(self.best[..n - 1].to_vec(), Reduce) {
            return;
        }
        if self.swap_tail_blocks() {
            return;
        }
        // Reducing a value can make the rest of the tape unnecessary.
        for i in 0..n {
            if self.attempt(self.best[..i].to_vec(), Reduce) {
                return;
            }
            for v in Self::lowered(self.best[i]) {
                self.replace(i, v, Reduce);
                let mut prefix = self.best[..=i].to_vec();
                prefix[i] = v;
                if self.attempt(prefix.clone(), Reduce) && self.best.len() < n {
                    return;
                }
                if i + 1 == n {
                    self.partial(&prefix);
                }
            }
        }
        // Try small increases before the power-of-two boundary probes.
        for i in 0..n - 1 {
            let b = self.best[i + 1];
            for v in Self::lowered(self.best[i]) {
                if [1, 2, 4].into_iter().any(|k| self.two(i, v, i + 1, b + k)) {
                    continue;
                }
                let mut k = 1;
                while k <= self.hi.min(128) {
                    self.two(i, v, i + 1, k - 1);
                    self.two(i, v, i + 1, k);
                    k *= 2;
                }
                self.two(i, v, i + 1, self.hi);
            }
        }
        for i in 0..n - 2 {
            for v in Self::lowered(self.best[i]) {
                let mut xs = self.best[..i + 2].to_vec();
                xs[i] = v;
                if self.attempt(xs, Reduce) {
                    return;
                }
            }
        }
        if n < self.max {
            let mut xs = self.best.clone();
            let a = xs[n - 2];
            xs[n - 2] = 0;
            self.partial(&xs);
            if a > 1 {
                xs[n - 2] = a - 1;
                self.partial(&xs);
            }
        }
    }
    fn redistribute(&mut self) {
        let n = self.best.len();
        if n > 1 {
            loop {
                let old = self.best.clone();
                for gap in 1..n.min(8) {
                    for i in (0..n - gap).rev() {
                        let j = i + gap;
                        let total = self.best[i] + self.best[j];
                        let (mut a, mut b) = (0, self.best[i]);
                        if self.two(i, 0, j, total) {
                            continue;
                        }
                        while b - a > 1 {
                            let mid = (a + b) / 2;
                            if self.two(i, mid, j, total - mid) {
                                b = mid;
                            } else {
                                a = mid;
                            }
                        }
                    }
                }
                if self.best == old {
                    break;
                }
            }
        }
    }
    fn lower_together(&mut self) {
        let n = self.best.len();
        if n > 1 {
            if self.best.iter().sum::<i64>() > self.hi {
                self.coordinated();
                return;
            }
            if n < self.max {
                self.attempt(self.best[..n - 1].to_vec(), Reduce);
                self.swap_tail_blocks();
            }
        }
        for k in 1..self.best.len() {
            if k < self.best.len() {
                self.attempt(self.best[..k].to_vec(), Reduce);
            }
        }
        let Some(&last) = self.best.last() else {
            return;
        };
        self.lower_tail(0);
        if last > 1 {
            self.lower_tail(last - 1);
        }
    }
    fn lower_tail(&mut self, x: i64) {
        let mut xs = self.best.clone();
        *xs.last_mut().unwrap() = x;
        self.attempt(xs.clone(), Reduce);
        self.partial(&xs);
    }
    fn partial(&mut self, xs: &[i64]) {
        if xs.len() < self.max {
            let mut partial = tape(xs, true);
            *partial.last_mut().unwrap() = Value::Flag(true);
            if !self
                .seen
                .keys()
                .any(|v| tape(v, true).starts_with(&partial))
            {
                for _ in 0..3 {
                    (self.evaluate)(&partial, false);
                }
            }
        }
    }
    fn neighbors(&mut self) {
        for i in 0..self.best.len() {
            self.replace(i, self.best[i] + 1, Probe);
            self.replace(i, self.hi, Probe);
        }
        if !self.best.is_empty() && self.best.len() < self.max {
            let mut rng = self.root.next_case();
            let mut xs = self.best.clone();
            loop {
                xs.push(rng.integer64(0, self.hi).unwrap());
                if xs.len() == self.max || !rng.continuation(self.p) {
                    // A continuation always runs, including repeated extensions.
                    let failed = (self.evaluate)(&tape(&xs, true), false);
                    self.seen.insert(xs, failed);
                    break;
                }
                // A probe may draw 16 extra nodes, including the last flag.
                if xs.len() == self.best.len() + 8 {
                    let mut prefix = tape(&xs, true);
                    *prefix.last_mut().unwrap() = Value::Flag(true);
                    (self.evaluate)(&prefix, false);
                    break;
                }
            }
        }
        for i in 0..self.best.len() {
            for d in 1..=5 {
                self.replace(i, self.best[i] + d, Inspect);
                self.replace(i, self.best[i] - d, Inspect);
            }
        }
    }
    fn simplify(&mut self) {
        if self.min > 0 {
            self.attempt(vec![0; self.min], Reduce);
        }
        loop {
            let previous = self.best.clone();
            for i in 0..self.best.len() {
                self.replace(i, 0, Reduce);
            }
            if previous == self.best {
                break;
            }
        }
    }
    fn reorder(&mut self) {
        if self.best.len() > 1 {
            let mut xs = self.best.clone();
            xs.sort_unstable();
            self.attempt(xs, Reduce);
        }
    }
    fn bisect(&mut self) {
        loop {
            let old = self.best.clone();
            for i in 0..self.best.len() {
                let (mut a, mut b) = (0, self.best[i]);
                while b - a > 1 {
                    let m = (a + b) / 2;
                    if self.replace(i, m, Reduce) {
                        b = m;
                    } else {
                        a = m;
                    }
                }
            }
            if old == self.best {
                break;
            }
        }
    }
    fn run(&mut self) {
        for i in 0..self.best.len() {
            if self.best[i] <= 10 {
                self.replace(i, 0, Inspect);
            }
        }
        // Dispatch by value so the passes can borrow the current callback
        // without requiring a static lifetime for a function pointer.
        #[derive(Clone, Copy)]
        enum Pass {
            Delete,
            Duplicates,
            Simplify,
            Reorder,
            Chunks,
            Binary,
            Bisect,
            Offset,
            Redistribute,
            LowerTogether,
            Neighbors,
        }
        use Pass::*;
        let mut passes = [
            Delete,
            Duplicates,
            Simplify,
            Reorder,
            Chunks,
            Binary,
            Bisect,
            Offset,
            Redistribute,
            LowerTogether,
            Neighbors,
        ];
        loop {
            let mut ranked = passes.map(|pass| {
                let before = self.best.clone();
                match pass {
                    Delete => self.delete(),
                    Duplicates => self.duplicates(),
                    Simplify => self.simplify(),
                    Reorder => self.reorder(),
                    Chunks => self.chunks(),
                    Binary => self.binary(),
                    Bisect => self.bisect(),
                    Offset => self.offset(),
                    Redistribute => self.redistribute(),
                    LowerTogether => self.lower_together(),
                    Neighbors => self.neighbors(),
                }
                let priority = aufheben::pass_priority(
                    before.len() as u32,
                    self.best.len() as u32,
                    self.best != before,
                );
                (priority, pass)
            });
            if ranked.iter().all(|(priority, _)| *priority == 2) {
                break;
            }
            // Stable ties keep their relative order from the previous sweep.
            ranked.sort_by_key(|&(priority, _)| priority);
            passes = ranked.map(|(_, pass)| pass);
        }
    }
}
impl<F: FnMut(&[Value], bool) -> bool> Minimize for Lists<'_, F> {
    fn current(&self) -> i64 {
        self.best[self.index]
    }
    fn magnitude(&mut self, x: i64) -> bool {
        if !self.replace(self.index, x, Reduce) {
            return false;
        }
        self.offset();
        true
    }
    fn prefix(&mut self, x: i64) -> bool {
        self.replace(self.index, x, Reduce)
    }
}
pub(crate) fn list(
    root: &mut Runner,
    min: usize,
    max: usize,
    p: f64,
    hi: i64,
    best: Vec<i64>,
    evaluate: impl FnMut(&[Value], bool) -> bool,
) -> Vec<i64> {
    let mut s = Lists {
        root,
        min,
        partials: Vec::new(),
        max,
        p,
        hi,
        checkpoint: best.clone(),
        changed: vec![false; best.len()],
        seen: HashMap::from([(best.clone(), true)]),
        best,
        index: 0,
        evaluate,
    };
    s.run();
    s.best
}

// An incomplete shrink callback has no completed list draw. Check the
// supplied prefix independently of final replay's forced stop repair.
fn callback(
    p: &Json,
    prefix: &[Value],
    variable: bool,
    trace: &mut Vec<String>,
    eligible: bool,
) -> bool {
    let mut draw = Draw {
        case: None,
        prefix: prefix.to_vec(),
        tape: Tape::default(),
        nodes: Vec::new(),
        remaining: 4096,
    };
    let completed = draw.draws(p);
    draw.nodes.truncate(prefix.len());
    let nodes = draw.nodes.join(",");
    let full = if variable {
        matches!(prefix.last(), Some(Value::Flag(false)))
    } else {
        prefix.len() == 2
    };
    let (draws, outcome) = match completed {
        Some(values) if full => {
            let outcome = verdict(p, &values, false).unwrap_or("interrupted");
            (values, outcome)
        }
        _ => ("[]".to_string(), "interrupted"),
    };
    let failed = outcome == "fail";
    let accepted = eligible && failed;
    trace.push(format!(r#"{{"phase":"shrink","draws":{draws},"choice_nodes":[{nodes}],"verdict":"{outcome}","accepted":{accepted}}}"#));
    failed
}

pub fn failure(
    p: &Json,
    trace: &mut Vec<String>,
    runner: &mut Runner,
    initial: &[Value],
) -> Option<String> {
    let min = p.int("minimum")? as usize;
    let max = p.int("maximum")? as usize;
    let hi = p.int("hi")?;
    let variable = min != max;
    if p.int("lo")? != 0
        || hi < 1
        || p.int("fail_at")? <= 0
        || max > 64
        || (variable && hi > u32::MAX as i64)
        || (!variable && (max != 2 || hi > i64::MAX / 4))
    {
        return None;
    }
    let mut xs = Vec::new();
    for v in initial {
        if let Value::Int(x) = v {
            xs.push(*x);
        }
    }
    for _ in 0..5 {
        trace.push(format!(
            r#"{{"phase":"unreported","draws":[{xs:?}],"verdict":"fail","choice_nodes":null}}"#
        ));
    }
    let best = if variable {
        let prob = 1.0 - 1.0 / (2.0 + (min.max(5) as f64).min((max - min) as f64 / 2.0));
        list(runner, min, max, prob, hi, xs, |prefix, eligible| {
            callback(p, prefix, true, trace, eligible)
        })
    } else {
        pair(hi, [xs[0], xs[1]], |prefix, eligible| {
            callback(p, &tape(prefix, false), false, trace, eligible)
        })
        .to_vec()
    };
    let mut draw = Draw {
        case: None,
        prefix: tape(&best, variable),
        tape: Tape::default(),
        nodes: Vec::new(),
        remaining: 4096,
    };
    let draws = draw.draws(p)?;
    if verdict(p, &draws, false)? != "fail" {
        return None;
    }
    let nodes = draw.nodes.join(",");
    trace.push(format!(
        r#"{{"phase":"final","draws":{draws},"choice_nodes":[{nodes}],"verdict":"fail"}}"#
    ));
    let blob = blob::encode(&draw.tape.values);
    Some(format!(
        r#"{{"status":"fail","draws":{draws},"blob":"{blob}"}}"#
    ))
}

#[test]
fn sum_minima_and_exact_replay() {
    use super::{generate, json, replay, verify};
    let mut random = Runner::new(17173, 32);
    for seed in 0..32 {
        let mut case = random.next_case();
        let hi = case.integer(2, 15).unwrap() as i64;
        let target = case.integer(1, hi as i32).unwrap() as i64;
        for min in [0, 2] {
            let p=json::parse(&format!(r#"{{"kind":"list","lo":0,"hi":{hi},"minimum":{min},"maximum":2,"fail_at":{target}}}"#)).unwrap();
            let run = json::parse(&generate(&p, seed, 128).unwrap()).unwrap();
            let result = run.get("result").unwrap();
            let best = if min == 0 {
                vec![target]
            } else {
                vec![0, target]
            };
            assert_eq!(
                result.get("draws").unwrap().encode(),
                format!("[{best:?}]").replace(" ", "")
            );
            let prefix = tape(&best, min == 0);
            assert_eq!(
                result.get("blob").unwrap().text(),
                Some(blob::encode(&prefix).as_str())
            );
            let response = json::parse(&replay(&p, prefix).unwrap()).unwrap();
            assert!(verify::same(
                response.get("event").unwrap(),
                run.get("trace").unwrap().array().unwrap().last().unwrap()
            ));
        }
    }
}

#[test]
fn swap_block_before_lowering_another_integer() {
    use super::{generate, json};
    let p = json::parse(
        r#"{"kind":"list","lo":0,"hi":2,"minimum":3,"maximum":7,"fail_at":8,"fail_through":8}"#,
    )
    .unwrap();
    let run = json::parse(&generate(&p, 8259420802386880836, 1).unwrap()).unwrap();
    let trace = run.get("trace").unwrap().array().unwrap();
    assert_eq!(trace.len(), 280);
    assert_eq!(trace[170].get("draws").unwrap().encode(), "[[0,0,2,2]]");
    assert_eq!(trace[171].get("draws").unwrap().encode(), "[[0,0,0,2,2,2]]");
    assert_eq!(aufheben::tail_swap(6, 3, 7, 2), Some(2));
    assert_eq!(aufheben::tail_swap(6, 4, 7, 2), None);
    assert_eq!(aufheben::tail_swap(6, 3, 6, 2), None);
}
