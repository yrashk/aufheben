//! Shrink a single variable vector of nonnegative integers.
use super::{HashMap, Minimize, Mode, Mode::*, search};
use crate::{Stream, Value};

pub(crate) fn tape(xs: &[i128], variable: bool) -> Vec<Value> {
    let mut out = Vec::new();
    for &x in xs {
        if variable {
            out.push(Value::Flag(true));
        }
        out.push(Value::Number(x.into()));
    }
    if variable {
        out.push(Value::Flag(false));
    }
    out
}

struct Lists<'a, F> {
    root: &'a mut Stream,
    min: usize,
    max: usize,
    p: f64,
    hi: i128,
    best: Vec<i128>,
    checkpoint: Vec<i128>,
    changed: Vec<bool>,
    partials: Vec<Vec<Value>>,
    seen: HashMap<Vec<i128>, bool>,
    index: usize,
    evaluate: F,
}

impl<F: FnMut(&[Value], bool) -> bool> Lists<'_, F> {
    fn attempt(&mut self, xs: Vec<i128>, mode: Mode) -> bool {
        if xs.len() < self.min {
            return false;
        }
        let better = (xs.len(), &xs) < (self.best.len(), &self.best);
        if !better && matches!(mode, Reduce) {
            return false;
        }
        let eligible = better && !matches!(mode, Inspect);
        let failed = *self.seen.entry(xs.clone()).or_insert_with(|| {
            if matches!(mode, Probe) {
                self.root.spawn();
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
    fn replace(&mut self, i: usize, x: i128, mode: Mode) -> bool {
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
        let lower = |s: &mut Self, x: i128| {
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
        search(|k| k < 128 && lower(self, v >> k));
        for step in [2, 1] {
            search(|k| lower(self, self.best[places[0]] - k * step));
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
    fn slots(&self) -> Vec<i128> {
        let mut ts = Vec::new();
        for &x in &self.best {
            ts.extend([1, x]);
        }
        ts.push(0);
        ts
    }
    fn raw(&mut self, ts: &[i128]) {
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
    fn repeat_cuts(&mut self, ts: &[i128]) {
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
    fn two(&mut self, i: usize, x: i128, j: usize, y: i128) -> bool {
        if y > self.hi {
            return false;
        }
        let mut xs = self.best.clone();
        xs[i] = x;
        xs[j] = y;
        self.attempt(xs, Reduce)
    }
    fn lowered(x: i128) -> impl Iterator<Item = i128> {
        (x > 0)
            .then_some(0)
            .into_iter()
            .chain((x > 1).then_some(x - 1))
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
            if self.best.iter().sum::<i128>() > self.hi {
                self.coordinated();
                return;
            }
            if n < self.max {
                self.attempt(self.best[..n - 1].to_vec(), Reduce);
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
    fn lower_tail(&mut self, x: i128) {
        let mut xs = self.best.clone();
        *xs.last_mut().unwrap() = x;
        self.attempt(xs.clone(), Reduce);
        self.partial(&xs);
    }
    fn partial(&mut self, xs: &[i128]) {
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
            let mut rng = self.root.spawn();
            let mut xs = self.best.clone();
            loop {
                xs.push(rng.integer(0, self.hi));
                if xs.len() == self.max || !rng.coin(self.p) {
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
    fn run(&mut self) {
        for i in 0..self.best.len() {
            if self.best[i] <= 10 {
                self.replace(i, 0, Inspect);
            }
        }
        enum Order {
            Normal,
            First,
            AfterDelete,
        }
        let mut order = Order::Normal;
        let mut structural = [Self::delete as fn(&mut Self), Self::duplicates];
        loop {
            let original = self.best.clone();
            if matches!(order, Order::First) {
                self.binary();
            }
            let priorities = structural.map(|pass| {
                let old = self.best.clone();
                pass(self);
                if self.best.len() < old.len() {
                    -1
                } else {
                    i32::from(old == self.best)
                }
            });
            if priorities[1] < priorities[0] {
                structural.swap(0, 1);
            }
            if matches!(order, Order::AfterDelete) {
                self.binary();
            }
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
            if self.best.len() > 1 {
                let mut xs = self.best.clone();
                xs.sort_unstable();
                self.attempt(xs, Reduce);
                self.chunks();
            }
            let before = self.best.clone();
            if matches!(order, Order::Normal) {
                self.binary();
            }
            order = if self.best.len() <= 1 || self.best == before {
                Order::Normal
            } else if original.len() == self.best.len() {
                Order::First
            } else if self.best.len() == self.min {
                Order::AfterDelete
            } else {
                Order::Normal
            };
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
            self.offset();
            if !self.best.is_empty() {
                self.redistribute();
            }
            self.neighbors();
            if original == self.best {
                break;
            }
        }
    }
}
impl<F: FnMut(&[Value], bool) -> bool> Minimize for Lists<'_, F> {
    fn current(&self) -> i128 {
        self.best[self.index]
    }
    fn magnitude(&mut self, x: i128) -> bool {
        if !self.replace(self.index, x, Reduce) {
            return false;
        }
        self.offset();
        true
    }
    fn prefix(&mut self, x: i128) -> bool {
        self.replace(self.index, x, Reduce)
    }
}
pub(crate) fn list(
    root: &mut Stream,
    min: usize,
    max: usize,
    p: f64,
    hi: i128,
    best: Vec<i128>,
    evaluate: impl FnMut(&[Value], bool) -> bool,
) -> Vec<i128> {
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
