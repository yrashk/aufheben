//! Minimize one integer choice in coordinates relative to the simplest value.
use std::collections::HashMap;

enum Mode {
    Reduce,
    Probe,
    Inspect,
}
use Mode::*;

struct Reducer<F> {
    lo: i128,
    hi: i128,
    best: i128,
    reflected: bool,
    seen: HashMap<i128, bool>,
    evaluate: F,
}

fn search(mut attempt: impl FnMut(i128) -> bool) {
    let mut k = 1;
    while attempt(k) {
        k = if k < 5 { k + 1 } else { k * 2 };
    }
    if k > 5 {
        let mut a = k / 2;
        while k - a > 1 {
            let m = a + (k - a) / 2;
            if attempt(m) { a = m } else { k = m }
        }
    }
}

fn rank(x: i128) -> i128 {
    2 * x.abs() - i128::from(x > 0)
}

impl<F: FnMut(i128, bool) -> bool> Reducer<F> {
    fn replace(&mut self, x: i128, mode: Mode) -> bool {
        if self.best == x {
            return true;
        }
        if !(self.lo..=self.hi).contains(&x) {
            return false;
        }
        let lower = rank(x) < rank(self.best);
        if !lower && matches!(mode, Reduce) {
            return false;
        }
        let eligible = lower && !matches!(mode, Inspect);
        let fails = *self
            .seen
            .entry(x)
            .or_insert_with(|| (self.evaluate)(x, eligible));
        if eligible && fails {
            self.best = x;
            return true;
        }
        false
    }
    fn magnitude(&mut self, x: i128) -> bool {
        self.replace(x, Reduce) || (x > 0 && self.replace(-x, Reduce))
    }
    fn by_index(&mut self, anchor: i128, d: i128) {
        // Interleave signs up to the nearer bound, then use the longer side.
        let paired = (-self.lo).min(self.hi);
        let distance = anchor.abs();
        let j = if distance <= paired {
            rank(anchor)
        } else {
            distance + paired
        } + d;
        if !(0..=self.hi - self.lo).contains(&j) {
            return;
        }
        let x = if j <= 2 * paired {
            if j % 2 != 0 { j / 2 + 1 } else { -j / 2 }
        } else if self.hi > -self.lo {
            j - paired
        } else {
            paired - j
        };
        self.replace(x, Probe);
    }
    fn bisect(&mut self) {
        if self.reflected {
            return;
        }
        let (mut a, mut b) = (0, self.best);
        while b - a > 1 {
            let m = a + (b - a) / 2;
            if self.replace(m, Reduce) {
                b = m;
            } else {
                a = m;
            }
        }
    }
    fn run(&mut self) {
        use Pass::*;
        enum Pass {
            Zero,
            Sign,
            Magnitude,
            Bind,
            Individual,
            Shorten,
            Mutate,
        }
        let mut passes = vec![Zero, Sign, Magnitude, Bind, Individual, Shorten, Mutate];
        loop {
            let mut improved = Vec::new();
            let mut idle = Vec::new();
            for pass in passes {
                let before = self.best;
                loop {
                    let old = self.best;
                    match pass {
                        Zero => {
                            self.replace(0, Reduce);
                        }
                        Sign => {
                            if old < 0 {
                                self.replace(-old, Reduce);
                            }
                        }
                        Magnitude => self.minimize(),
                        // These passes can be separated by a productive mutation.
                        Bind => self.bisect(),
                        Individual => {
                            self.bisect();
                            if self.best == old {
                                self.replace(old - old.signum(), Inspect);
                            }
                        }
                        Shorten => {
                            self.by_index(old, 1);
                            self.replace(if self.hi > -self.lo { self.hi } else { self.lo }, Probe);
                        }
                        Mutate => {
                            for d in 1..=5 {
                                self.by_index(old, d);
                                self.by_index(old, -d);
                            }
                            break;
                        }
                    }
                    if self.best == old {
                        break;
                    }
                }
                if self.best == before {
                    idle.push(pass);
                } else {
                    improved.push(pass);
                }
            }
            if improved.is_empty() {
                return;
            }
            improved.extend(idle);
            passes = improved;
        }
    }
}

pub(super) fn integer(
    lo: i128,
    hi: i128,
    value: i128,
    mut evaluate: impl FnMut(i128, bool) -> bool,
) -> i128 {
    let origin = 0i128.clamp(lo, hi);
    let sign = if hi < 0 { -1 } else { 1 };
    let best = (value - origin) * sign;
    let mut reducer = Reducer {
        lo: if hi < 0 { 0 } else { lo - origin },
        hi: if hi < 0 { hi - lo } else { hi - origin },
        best,
        reflected: hi < 0,
        seen: HashMap::from([(best, true)]),
        evaluate: |x, eligible| evaluate(origin + sign * x, eligible),
    };
    reducer.run();
    origin + sign * reducer.best
}

trait Minimize {
    fn current(&self) -> i128;
    fn magnitude(&mut self, x: i128) -> bool;
    fn prefix(&mut self, x: i128) -> bool;
    fn minimize(&mut self) {
        self.magnitude(0);
        self.magnitude(1);
        let initial = self.current().abs();
        let size = i128::from(128 - initial.leading_zeros());
        search(|k| k < size && self.magnitude(initial % (1i128 << (size - k))));
        let base = self.current().abs();
        if base > 255 {
            self.magnitude(base >> (base.ilog2() - 7));
            self.magnitude(base & 255);
        }
        while self.current() != 0 {
            let before = self.current().abs();
            search(|k| k < 128 && self.magnitude(before >> k));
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
impl<F: FnMut(i128, bool) -> bool> Minimize for Reducer<F> {
    fn current(&self) -> i128 {
        self.best
    }
    fn magnitude(&mut self, x: i128) -> bool {
        Reducer::magnitude(self, x)
    }
    fn prefix(&mut self, x: i128) -> bool {
        self.replace(x, Reduce)
    }
}

mod pair;
pub(super) use pair::pair;
mod list;
pub(super) use list::{list, tape};
pub(super) mod clones;
