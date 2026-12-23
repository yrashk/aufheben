// Branch probabilities follow the profile in implementations/rust/src/tree.rs.
// Failed subtrees still close spans and consume their choices.
use super::{integer_json, Draw, Json, Value};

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

impl Draw {
    fn branch(&mut self, p: f64, retry: Option<bool>, forced: bool) -> Option<bool> {
        let span = self.tape.start("raw.bool");
        let bit = if forced {
            false
        } else {
            match self.prefix.get(self.nodes.len()) {
                Some(Value::Flag(x)) => *x,
                Some(_) if self.case.is_some() => true,
                Some(_) => return None,
                None => match retry {
                    Some(b) if self.case.is_some() => b,
                    _ => self.case.as_mut()?.boolean(p)?,
                },
            }
        };
        self.flag(p, bit, forced);
        self.tape.end(span);
        Some(bit)
    }

    fn subtree(&mut self, p: &Json, state: &mut Attempt, level: usize) -> Option<Option<String>> {
        let chance = if level == state.depth {
            0.0
        } else if level < state.boundary {
            GROW
        } else if level == state.boundary {
            state.middle
        } else {
            state.tail
        };
        if !self.branch(chance, None, chance == 0.0)? {
            if state.left == 0 {
                return Some(None);
            }
            state.left -= 1;
            return Some(Some(integer_json(self.element(p)?)));
        }
        let pair = self.tape.start("pair");
        let mut parts = Vec::new();
        for _ in 0..2 {
            let span = self.tape.start("tree");
            let part = self.subtree(p, state, level + 1)?;
            self.tape.end(span);
            if let Some(s) = part {
                parts.push(s);
            } else {
                self.tape.end(pair);
                return Some(None);
            }
        }
        self.tape.end(pair);
        Some(Some(format!("[{}]", parts.join(","))))
    }

    pub(super) fn tree(&mut self, p: &Json) -> Option<Option<String>> {
        let depth = usize::try_from(p.int("depth")?).ok()?;
        let max = usize::try_from(p.int("leaves")?).ok()?;
        if depth > 64 || max == 0 || max > 4096 {
            return None;
        }
        let outer = self.tape.start("tree");
        let body = self.tape.start("tree");
        let target = if max == 1 || !self.branch(0.75, None, false)? {
            1
        } else {
            let span = self.tape.start("raw.int");
            let x = match self.prefix.get(self.nodes.len()) {
                Some(Value::Int(v)) if *v >= 2 && *v <= max as i64 => *v,
                Some(_) if self.case.is_some() => 3.min(max as i64),
                Some(_) => return None,
                None => 2 + self.case.as_mut()?.tree_index((max - 1) as u64) as i64,
            };
            self.record_integer(2, max as i64, x, span) as usize
        };
        let mut retries = 0;
        for round in 0..9 {
            let effective = (target >> round).max(1);
            let tail = 1.0 / (2.0 * (2.0 + round as f64) - 1.0);
            let (boundary, middle, _) = profile(effective as f64, tail, depth);
            let mut state = Attempt {
                depth,
                left: max,
                boundary,
                middle,
                tail,
            };
            if let Some(tree) = self.subtree(p, &mut state, 0)? {
                let reachable = profile(effective as f64, 0.0, depth).2;
                let short =
                    2 * (max - state.left) < effective && effective as f64 <= 2.0 * reachable;
                if !self.branch(0.5, Some(short), retries >= 2)? {
                    self.tape.end(body);
                    self.tape.end(outer);
                    return Some(Some(format!("[{tree}]")));
                }
                retries += 1;
            }
        }
        Some(None)
    }
}
