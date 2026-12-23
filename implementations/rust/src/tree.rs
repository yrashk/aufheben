//! Binary recursive generators. Every completed branch has exactly two children,
//! so the observed mean arity stays at two throughout retries.
use crate::{Choice, Phase, TestCase, Value, collections::Interrupted};
use std::panic::resume_unwind;

const GROW: f64 = 0.95;

fn profile(target: f64, tail: f64, depth: usize) -> (usize, f64, f64) {
    if depth == 0 {
        return (0, tail, 1.);
    }
    let step = |x: f64| (1. - GROW) + GROW * 2. * x;
    let mut lo = (1. - tail) / (1. - 2. * tail);
    let mut hi = step(lo);
    let mut boundary = 0;
    while hi < target && boundary < depth {
        lo = hi;
        hi = step(lo);
        boundary += 1;
    }
    if hi <= target {
        (boundary, GROW, hi)
    } else if lo >= target {
        (boundary, tail, lo)
    } else {
        (
            boundary,
            tail + (GROW - tail) * ((target - lo) / (hi - lo)),
            target,
        )
    }
}

struct Attempt {
    depth: usize,
    left: usize,
    boundary: usize,
    middle: f64,
    tail: f64,
}

impl Attempt {
    fn subtree<T>(
        &mut self,
        tc: &TestCase,
        level: usize,
        leaf: &mut impl FnMut() -> T,
        pair: &impl Fn(T, T) -> T,
    ) -> Option<T> {
        let p = if level == self.depth {
            0.
        } else if level < self.boundary {
            GROW
        } else if level == self.boundary {
            self.middle
        } else {
            self.tail
        };
        let split = if p == 0. {
            tc.forced_tree_stop(p)
        } else {
            tc.flag(p)
        };
        if !split {
            self.left = self.left.checked_sub(1)?;
            return Some(leaf());
        }
        tc.span("pair", || {
            let mut child = || tc.span("tree", || self.subtree(tc, level + 1, leaf, pair));
            Some(pair(child()?, child()?))
        })
    }
}

impl TestCase {
    fn tree_target(&self, max: usize) -> usize {
        if max == 1 || !self.flag(0.75) {
            return 1;
        }
        self.span("raw.int", || {
            let mut s = self.0.borrow_mut();
            let value = match s.next() {
                Some(Value::Number(x)) if x >= 2.into() && x <= max.into() => {
                    usize::try_from(x).unwrap()
                }
                Some(_) if s.phase == Phase::Generate => max.min(3),
                Some(_) => panic!("incompatible tree target"),
                None => s.rng.as_mut().map_or(2, |r| {
                    let n = (max - 1) as u64;
                    let product = r.word() as u128 * n as u128;
                    let low = product as u64;
                    let carry = low > n.wrapping_neg()
                        && low
                            .overflowing_add(((r.word() as u128 * n as u128) >> 64) as u64)
                            .1;
                    2 + (product >> 64) as usize + usize::from(carry)
                }),
            };
            s.nodes.push(Choice::Integer {
                value: value as i128,
                lo: 2,
                hi: max as i128,
            });
            value
        })
    }

    // The tape cursor follows nodes.len(). A forced stop occupies a slot
    // even when its recorded value is stale or the tape has ended.
    fn forced_tree_stop(&self, p: f64) -> bool {
        self.span("raw.bool", || {
            self.0.borrow_mut().nodes.push(Choice::Boolean {
                value: false,
                p,
                forced: true,
            });
            false
        })
    }

    // This choice records a budget decision. It consumes no random word.
    fn retry_tree(&self, retry: bool, forced: bool) -> bool {
        if forced {
            return self.forced_tree_stop(0.5);
        }
        self.span("raw.bool", || {
            let mut s = self.0.borrow_mut();
            let value = match s.next() {
                Some(Value::Flag(b)) => b,
                Some(_) if s.phase == Phase::Generate => true,
                Some(_) => panic!("incompatible tree retry"),
                None => s.rng.is_some() && retry,
            };
            s.nodes.push(Choice::Boolean {
                value,
                p: 0.5,
                forced,
            });
            value
        })
    }

    /// Draw a depth-first binary tree. The leaf callback draws one terminal
    /// value and the pure pair constructor combines two completed subtrees.
    pub fn binary_tree<T>(
        &self,
        depth: usize,
        max_leaves: usize,
        mut leaf: impl FnMut() -> T,
        pair: impl Fn(T, T) -> T,
    ) -> T {
        assert!(depth <= 64 && max_leaves > 0, "invalid tree limits");
        self.span("tree", || {
            let target = self.tree_target(max_leaves);
            let mut reprices = 0;
            for attempt in 0..9 {
                let effective = (target >> attempt).max(1);
                let tail = 1. / (2. * (2. + attempt as f64) - 1.);
                let (boundary, middle, _) = profile(effective as f64, tail, depth);
                let mut state = Attempt {
                    depth,
                    left: max_leaves,
                    boundary,
                    middle,
                    tail,
                };
                let Some(value) = state.subtree(self, 0, &mut leaf, &pair) else {
                    continue;
                };
                let leaves = max_leaves - state.left;
                let reachable = profile(effective as f64, 0., depth).2;
                let short = 2 * leaves < effective && effective as f64 <= 2. * reachable;
                if !self.retry_tree(short, reprices >= 2) {
                    return value;
                }
                reprices += 1;
            }
            resume_unwind(Box::new(Interrupted))
        })
    }
}
