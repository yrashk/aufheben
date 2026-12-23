// A mutation supplies a tentative prefix. Failure replay is strict and
// must never use the generation fallback for incompatible choices.
use super::{Json, Runner};

#[derive(Clone, PartialEq)]
pub enum Value {
    Float(u64),
    Bytes(Vec<u8>),
    Text(Vec<u32>),
    Child(Vec<Value>),
    Int(i64),
    Wide(i128),
    Big(super::big::Big),
    Flag(bool),
}

#[derive(Clone, PartialEq)]
pub enum Bounds {
    Float(u32, u64, u64),
    Bytes(usize, usize),
    Text(usize, usize),
    Child,
    Int(i128, i128),
    Big(super::big::Big, super::big::Big),
    Flag(f64),
}

type Range = (usize, usize);

pub fn shape(p: &Json) -> Option<String> {
    let kind = p.get("kind")?.text()?;
    match kind {
        // Probability constrains copying after a pair of spans is selected.
        "weighted" => Some("boolean".into()),
        "sequence" => Some(format!("sequence({})", shape(p.get("element")?)?)),
        "tuple" | "branch" => {
            let mut parts = Vec::new();
            for item in p.get("parts")?.array()? {
                parts.push(shape(item)?);
            }
            Some(format!("{kind}({})", parts.join(",")))
        }
        _ => Some(kind.into()),
    }
}

#[derive(Default)]
pub struct Tape {
    pub values: Vec<Value>,
    pub bounds: Vec<Bounds>,
    groups: Vec<(String, Vec<Range>)>,
    pub internal_fields: bool,
}

impl Tape {
    pub fn start(&mut self, key: &str) -> Range {
        let pos = self.values.len();
        if self.internal_fields {
            return (usize::MAX, pos);
        }
        for (i, (label, _)) in self.groups.iter().enumerate() {
            if label == key {
                return (i, pos);
            }
        }
        self.groups.push((key.into(), Vec::new()));
        (self.groups.len() - 1, pos)
    }

    pub fn end(&mut self, (group, pos): Range) {
        if group == usize::MAX {
            return;
        }
        self.groups[group].1.push((pos, self.values.len()));
    }
}

#[derive(Default)]
pub struct Mutator {
    source: Tape,
    seen: Vec<Vec<Value>>,
    tries: usize,
}

impl Mutator {
    pub fn remember(&mut self, mut tape: Tape, source: bool) {
        self.seen.push(tape.values.clone());
        if source {
            for (_, spans) in &mut tape.groups {
                spans.sort_unstable();
                spans.dedup();
            }
            tape.groups.retain(|(_, spans)| spans.len() > 1);
            self.tries = if tape.groups.is_empty() { 0 } else { 5 };
            self.source = tape;
        }
    }

    pub fn prefix(&mut self, rng: &mut Runner) -> Option<Vec<Value>> {
        let t = &self.source;
        while self.tries > 0 {
            self.tries -= 1;
            let group = &t.groups[rng.choose(t.groups.len())?].1;
            let i = rng.choose(group.len())?;
            let mut j = rng.choose(group.len() - 1)?;
            if j >= i {
                j += 1;
            }
            let (a, b) = group[i.min(j)];
            let (c, d) = group[i.max(j)];
            if a == b || c == d || t.bounds[a] != t.bounds[c] {
                continue;
            }
            let v = &t.values;
            let mut trial = Vec::new();
            if d <= b {
                trial.extend_from_slice(&v[..c]);
                trial.extend_from_slice(&v[a..]);
            } else if b <= c {
                let copy = if rng.copy_left() { &v[a..b] } else { &v[c..d] };
                trial.extend_from_slice(&v[..a]);
                trial.extend_from_slice(copy);
                trial.extend_from_slice(&v[b..c]);
                trial.extend_from_slice(copy);
                trial.extend_from_slice(&v[d..]);
            } else {
                continue;
            }
            if !self.seen.contains(&trial) {
                return Some(trial);
            }
        }
        None
    }
}
