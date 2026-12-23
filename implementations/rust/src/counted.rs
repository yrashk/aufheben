//! Reduction of a counted sequence with a count predicate or an empty failing minimum.
use super::{Phase, Stream, TestCase};
use std::collections::HashSet;

impl TestCase {
    /// Draw the length first, then one integer per element. With sizing,
    /// the upper bound for an element is the maximum divided by the length.
    /// Use one sequence per property. Positive minima assume a count-only verdict.
    /// Generation allows maxima through 65. Replay checks the actual count
    /// against the remaining tape before allocating the result.
    pub fn draw_counted(&self, maximum: usize, sized: bool) -> Vec<i128> {
        let available = {
            let mut state = self.0.lock();
            assert!(state.nodes.is_empty(), "expected an initial counted draw");
            state.counted = Some((maximum, sized));
            // Generation can carry a partial copy tape. Only final replay
            // must fit the entire suffix without generating new choices.
            if state.phase == Phase::Final {
                state.replay.as_ref().map(|xs| xs.len().saturating_sub(1))
            } else {
                assert!(maximum <= 65, "count generation maximum exceeds 65");
                None
            }
        };
        let draw = |hi| self.span("integer", || self.integer(0, hi as i128));
        let count = draw(maximum) as usize;
        if let Some(remaining) = available {
            assert!(count <= remaining, "missing counted elements");
        }
        let bound = if sized {
            maximum / count.max(1)
        } else {
            maximum
        };
        (0..count).map(|_| draw(bound)).collect()
    }
}

fn zeros(n: usize) -> Vec<usize> {
    let mut xs = vec![0; n + 1];
    xs[0] = n;
    xs
}

fn with(xs: &[usize], i: usize, value: usize) -> Vec<usize> {
    let mut out = xs.to_vec();
    out[i] = value;
    out
}

// Maintain tape order even when several distinct groups are repeated.
fn duplicates(xs: &[usize]) -> Vec<usize> {
    xs.iter()
        .enumerate()
        .filter_map(|(i, &x)| {
            (x != 0 && !xs[..i].contains(&x) && xs[i + 1..].contains(&x)).then_some(x)
        })
        .collect()
}

struct Reducer<'a, F> {
    seen: HashSet<Vec<usize>>,
    rng: &'a mut Stream,
    evaluate: F,
    hi: usize,
    sized: bool,
}

impl<F: FnMut(&[i128], bool) -> bool> Reducer<'_, F> {
    fn bound(&self, k: usize) -> usize {
        if self.sized {
            self.hi / k.max(1)
        } else {
            self.hi
        }
    }
    // A continuation gets a separate child even when the tape is complete.
    fn probe(&mut self, mut xs: Vec<usize>, extra: usize, eligible: bool) -> bool {
        if extra > 0 {
            let mut child = self.rng.spawn();
            let bound = self.bound(xs[0]) as i128;
            let needed = xs[0] + 1 - xs.len();
            xs.extend((0..extra.min(needed)).map(|_| child.integer(0, bound) as usize));
        }
        let tape: Vec<_> = xs.iter().map(|&v| v as i128).collect();
        self.seen.insert(xs);
        (self.evaluate)(&tape, eligible)
    }

    fn attempt(&mut self, xs: Vec<usize>, eligible: bool) {
        if !self.seen.contains(&xs) {
            let failed = self.probe(xs, 0, eligible);
            assert!(!eligible || failed, "expected a count-only predicate");
        }
    }

    fn empty(&mut self, initial: &[usize]) {
        let n = initial[0];
        if n > 10 {
            // Large counts are outside the coarse zero pass. Inspect small
            // elements and try each repeated value before changing the count.
            for (i, &x) in initial.iter().enumerate() {
                if (1..=10).contains(&x) {
                    self.probe(with(initial, i, 0), 0, false);
                }
            }
            let mut best = initial.to_vec();
            for x in duplicates(initial) {
                if x == n {
                    break;
                }
                best.iter_mut().filter(|v| **v == x).for_each(|v| *v = 0);
                self.attempt(best.clone(), true);
            }
            self.attempt(vec![0], true);
        }
        for _ in 0..=usize::from(n > 10) {
            if self.hi > 0 {
                self.probe(vec![1], 16, false);
            }
            if self.hi > 1 {
                self.probe(vec![self.hi], 16, false);
            }
            for _ in 0..6 {
                for k in 2..self.hi.min(6) {
                    if k != n {
                        self.probe(vec![k], 0, false);
                    }
                }
            }
        }
    }

    fn many(&mut self, mut best: Vec<usize>) {
        let m = best[0];
        let bound = self.bound(m);
        loop {
            let before = best.clone();
            for x in duplicates(&before) {
                if x == m {
                    for k in [m / 2, m - 2, m - 1] {
                        self.attempt(
                            best[..=k]
                                .iter()
                                .map(|&v| if v == m { k } else { v })
                                .collect(),
                            false,
                        );
                    }
                }
                if best[1..].iter().filter(|&&v| v == x).count() >= 2 {
                    best[1..]
                        .iter_mut()
                        .filter(|v| **v == x)
                        .for_each(|v| *v = 0);
                    self.attempt(best.clone(), true);
                }
            }
            if before == best {
                break;
            }
        }
        for i in 1..=m {
            best[i] = 0;
            self.attempt(best.clone(), true);
        }
        for i in m.saturating_sub(8).max(1)..m {
            let prefix = zeros(m - 1)[..=i].to_vec();
            if !self.seen.iter().any(|xs| xs.starts_with(&prefix)) {
                self.attempt(prefix, false);
            }
        }
        // Integer search followed by suffix deletion and redistribution.
        let masked = m - (1 << m.ilog2());
        for k in [1, masked, m / 2, m / 3, m / 5, m / 7, m / 10, m - 2, m - 1] {
            if k > 0 {
                self.attempt(zeros(k), false);
            }
        }
        for i in 0..8.min(m) {
            let mut k = m / 2;
            while k < m {
                if i == 0 {
                    self.attempt(zeros(k), false);
                } else if i <= k && m - k <= bound {
                    self.attempt(with(&zeros(k), i, m - k), false);
                }
                k = (k + 1).max((m + k) / 2);
            }
        }
        for i in 1..m.min(4) {
            for x in [2, 4, 3, 7, 8, bound] {
                if x <= bound {
                    self.attempt(with(&zeros(m - 1), i, x), false);
                }
            }
        }
    }

    fn sweep(&mut self, n: usize, base: &[usize], changed: bool, floor: usize) {
        let m = base.len() - 1;
        let bound = self.bound(m);
        for _ in 0..=usize::from(changed) {
            if m < self.hi {
                self.probe(with(&base, 0, m + 1), 16, false);
            }
            if m + 1 < self.hi {
                self.probe(with(&base, 0, self.hi), 16, false);
            }
            for i in 1..=m {
                for x in [floor + 1, bound] {
                    if x > bound { continue; }
                    let xs = with(&base, i, x);
                    if !self.seen.contains(&xs) {
                        self.probe(xs, 16, false);
                    }
                }
            }
            for _ in 0..6 {
                for delta in 1..=5 {
                    let k = m + delta;
                    if k <= self.hi {
                        if delta != 1 && k != self.hi && (k != n || changed) {
                            self.probe(with(&base, 0, k), 0, false);
                        }
                        if self.bound(k) != bound {
                            for _ in 0..5 {
                                self.probe(vec![k], m, false);
                            }
                        }
                    }
                    if m >= 3 && m > delta {
                        self.attempt(zeros(m - delta), false);
                    }
                }
                for i in 1..=m {
                    for x in floor + 1..=(floor + 5).min(bound) {
                        self.attempt(with(&base, i, x), false);
                    }
                }
            }
        }
    }
}

pub(super) fn reduce(
    rng: &mut Stream,
    (hi, sized): (usize, bool),
    initial: &[i128],
    unit: bool,
    evaluate: impl FnMut(&[i128], bool) -> bool,
) -> Vec<i128> {
    let xs: Vec<_> = initial.iter().map(|&x| x as usize).collect();
    let n = xs[0];
    assert!(!unit || xs.get(1).is_some_and(|&x| x > 0), "unit reduction requires a positive first reading");
    let mut r = Reducer {
        rng,
        hi,
        sized,
        evaluate,
        seen: HashSet::from([xs.clone()]),
    };
    if n == 0 || n > 10 || r.probe(vec![0], 0, false) {
        r.empty(&xs);
        return vec![0];
    }
    assert!(hi <= 10, "unsupported positive count reduction");
    // Find the first failing prefix using the real callback. Each passing
    // shorter prefix also gets three independent continuation attempts.
    let mut m = 1;
    while m < n {
        if r.probe(with(&xs[..=m], 0, m), 0, true) {
            break;
        }
        for _ in 0..3 {
            r.probe(vec![m], 16, false);
        }
        m += 1;
    }
    let best = with(&xs[..=m], 0, m);
    let mut minimum = zeros(m);
    minimum[1] = usize::from(unit);
    let changed = best != minimum;
    for i in 1..=m {
        r.attempt(with(&best, i, 0), false);
    }
    if unit && xs[1] > 1 {
        if xs[1] != n {
            for _ in 0..2 {
                r.probe(vec![xs[1]], 0, false);
            }
        }
        r.attempt(minimum.clone(), true);
    }
    if m == 2 {
        if best[1] == 2 {
            r.attempt(vec![1, 1], false);
        }
        if best[1] != 0 && best[2] != 0 {
            r.attempt(zeros(2), true);
        }
        let bound = r.bound(2);
        for x in [0, 1, 2, 4, 3, 7, 8, bound] {
            if x <= bound {
                r.attempt(vec![1, x], false);
            }
        }
    } else if m >= 3 {
        r.many(best);
    }
    r.sweep(n, &minimum, changed, usize::from(unit));
    minimum.into_iter().map(|x| x as i128).collect()
}
