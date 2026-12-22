//! Coordinated reductions for two bounded nonnegative integer choices.
use super::{HashMap, Minimize, Mode, Mode::*, search};
type Pair = [i128; 2];
struct Pairs<F> {
    best: Pair,
    hi: i128,
    checkpoint: Pair,
    changed: [bool; 2],
    seen: HashMap<Pair, bool>,
    evaluate: F,
    index: usize,
    improvements: usize,
}
impl<F: FnMut(&[i128], bool) -> bool> Pairs<F> {
    fn attempt(&mut self, x: Pair, mode: Mode) -> bool {
        if self.improvements >= 500 || x.iter().any(|n| !(0..=self.hi).contains(n)) {
            return false;
        }
        if x >= self.best && matches!(mode, Reduce) {
            return false;
        }
        let eligible = x < self.best && !matches!(mode, Inspect);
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
    fn replace(&mut self, i: usize, n: i128, mode: Mode) -> bool {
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
        search(|k| k < 128 && self.attempt([a >> k; 2], Reduce));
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
impl<F: FnMut(&[i128], bool) -> bool> Minimize for Pairs<F> {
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
pub(crate) fn pair(hi: i128, best: Pair, evaluate: impl FnMut(&[i128], bool) -> bool) -> Pair {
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
