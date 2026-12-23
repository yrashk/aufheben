// Count-only failures. The callback always observes the count, followed
// by as many elements as the proposed tape and continuation supply.
use super::{blob, verdict, Draw, Json, Runner, Tape, Value};

struct Search<'a> {
    p: &'a Json,
    high: usize,
    sized: bool,
    trace: &'a mut Vec<String>,
    rng: &'a mut Runner,
    seen: Vec<Vec<usize>>,
}

fn empty(count: usize) -> Vec<usize> {
    let mut xs = vec![0; count + 1];
    xs[0] = count;
    xs
}

fn change(xs: &[usize], i: usize, x: usize) -> Vec<usize> {
    let mut next = xs.to_vec();
    next[i] = x;
    next
}

fn repeated(xs: &[usize]) -> Vec<usize> {
    let mut out = Vec::new();
    for (i, &x) in xs.iter().enumerate() {
        if x != 0 && !out.contains(&x) && xs[i + 1..].contains(&x) {
            out.push(x);
        }
    }
    out
}

fn tape(xs: &[usize]) -> Vec<Value> {
    xs.iter().map(|&x| Value::Int(x as i64)).collect()
}

impl Search<'_> {
    fn bound(&self, n: usize) -> usize {
        aufheben::element_bound(self.high as u32, n as u32, self.sized) as usize
    }

    fn probe(&mut self, mut xs: Vec<usize>, extra: usize, eligible: bool) -> Option<bool> {
        let n = xs[0];
        let bound = self.bound(n);
        // A continuation reserves a child even for a complete prefix.
        if extra > 0 {
            let mut child = self.rng.next_case();
            let take = aufheben::continuation_size(n as u32, (xs.len() - 1) as u32, extra as u32)?;
            for _ in 0..take {
                xs.push(child.integer(0, bound as i32)? as usize);
            }
        }
        let mut draw = Draw {
            case: None,
            prefix: tape(&xs),
            tape: Tape::default(),
            remaining: 4096,
            nodes: Vec::new(),
        };
        draw.counted_integer(self.high as i64)?;
        for _ in 1..xs.len() {
            draw.counted_integer(bound as i64)?;
        }
        let result = if xs.len() == n + 1 {
            verdict(self.p, &format!("{xs:?}"), false)?
        } else {
            "interrupted"
        };
        let fails = result == "fail";
        let accepted = eligible && fails;
        let nodes = draw.nodes.join(",");
        self.trace.push(format!(r#"{{"phase":"shrink","draws":{xs:?},"choice_nodes":[{nodes}],"verdict":"{result}","accepted":{accepted}}}"#));
        self.seen.push(xs);
        Some(fails)
    }

    fn once(&mut self, xs: Vec<usize>, eligible: bool) -> Option<()> {
        if !self.seen.contains(&xs) && !self.probe(xs, 0, eligible)? && eligible {
            return None;
        }
        Some(())
    }

    fn zero(&mut self, start: &[usize]) -> Option<()> {
        let n = start[0];
        if n > 10 {
            for (i, &x) in start.iter().enumerate() {
                if x > 0 && x <= 10 {
                    self.probe(change(start, i, 0), 0, false)?;
                }
            }
            let mut best = start.to_vec();
            for x in repeated(start) {
                if x == n {
                    break;
                }
                for v in &mut best {
                    if *v == x {
                        *v = 0;
                    }
                }
                self.once(best.clone(), true)?;
            }
            self.once(vec![0], true)?;
        }
        for _ in 0..=usize::from(n > 10) {
            if self.high >= 1 {
                self.probe(vec![1], 16, false)?;
            }
            if self.high >= 2 {
                self.probe(vec![self.high], 16, false)?;
            }
            for _ in 0..6 {
                for k in 2..self.high.min(6) {
                    if k != n {
                        self.probe(vec![k], 0, false)?;
                    }
                }
            }
        }
        Some(())
    }

    fn groups(&mut self, mut best: Vec<usize>) -> Option<()> {
        let m = best[0];
        let bound = self.bound(m);
        loop {
            let before = best.clone();
            for x in repeated(&before) {
                if x == m {
                    for k in [m / 2, m - 2, m - 1] {
                        let shorter = best[..=k]
                            .iter()
                            .map(|&v| if v == m { k } else { v })
                            .collect();
                        self.once(shorter, false)?;
                    }
                }
                if best[1..].iter().filter(|&&v| v == x).count() > 1 {
                    for v in &mut best[1..] {
                        if *v == x {
                            *v = 0;
                        }
                    }
                    self.once(best.clone(), true)?;
                }
            }
            if before == best {
                break;
            }
        }
        for i in 1..=m {
            best[i] = 0;
            self.once(best.clone(), true)?;
        }
        let short = empty(m - 1);
        for i in m.saturating_sub(8).max(1)..m {
            if !self.seen.iter().any(|xs| xs.starts_with(&short[..=i])) {
                self.once(short[..=i].to_vec(), false)?;
            }
        }
        let leading = 1usize << (usize::BITS - 1 - m.leading_zeros());
        for k in [
            1,
            m - leading,
            m / 2,
            m / 3,
            m / 5,
            m / 7,
            m / 10,
            m - 2,
            m - 1,
        ] {
            if k > 0 {
                self.once(empty(k), false)?;
            }
        }
        for i in 0..m.min(8) {
            let mut k = m / 2;
            while k < m {
                if i == 0 {
                    self.once(empty(k), false)?;
                } else if i <= k && m - k <= bound {
                    self.once(change(&empty(k), i, m - k), false)?;
                }
                k = (k + 1).max((k + m) / 2);
            }
        }
        for i in 1..m.min(4) {
            for x in [2, 4, 3, 7, 8, bound] {
                if x <= bound {
                    self.once(change(&short, i, x), false)?;
                }
            }
        }
        Some(())
    }

    fn neighbors(&mut self, n: usize, m: usize, changed: bool) -> Option<()> {
        let base = empty(m);
        let bound = self.bound(m);
        for _ in 0..=usize::from(changed) {
            if m < self.high {
                self.probe(change(&base, 0, m + 1), 16, false)?;
            }
            if m + 1 < self.high {
                self.probe(change(&base, 0, self.high), 16, false)?;
            }
            for i in 1..=m {
                for x in [1, bound] {
                    let trial = change(&base, i, x);
                    if !self.seen.contains(&trial) {
                        self.probe(trial, 16, false)?;
                    }
                }
            }
            for _ in 0..6 {
                for delta in 1..=5 {
                    let k = m + delta;
                    if k <= self.high {
                        if delta > 1 && k < self.high && (changed || k != n) {
                            self.probe(change(&base, 0, k), 0, false)?;
                        }
                        if self.bound(k) != bound {
                            for _ in 0..5 {
                                self.probe(vec![k], m, false)?;
                            }
                        }
                    }
                    if m >= 3 && m > delta {
                        self.once(empty(m - delta), false)?;
                    }
                }
                for i in 1..=m {
                    for x in 1..=bound.min(5) {
                        self.once(change(&base, i, x), false)?;
                    }
                }
            }
        }
        Some(())
    }

    fn minimize(&mut self, start: &[usize]) -> Option<usize> {
        let n = start[0];
        if n == 0 || n > 10 || self.probe(vec![0], 0, false)? {
            self.zero(start)?;
            return Some(0);
        }
        if self.high > 10 {
            return None;
        }
        let mut m = 1;
        while m < n {
            if self.probe(change(&start[..=m], 0, m), 0, true)? {
                break;
            }
            for _ in 0..3 {
                self.probe(vec![m], 16, false)?;
            }
            m += 1;
        }
        let best = change(&start[..=m], 0, m);
        let changed = best[1..].iter().any(|&x| x != 0);
        for i in 1..=m {
            self.once(change(&best, i, 0), false)?;
        }
        if m == 2 {
            if best[1] == 2 {
                self.once(vec![1, 1], false)?;
            }
            if best[1] != 0 && best[2] != 0 {
                self.once(empty(2), true)?;
            }
            let bound = self.bound(2);
            for x in [0, 1, 2, 4, 3, 7, 8, bound] {
                if x <= bound {
                    self.once(vec![1, x], false)?;
                }
            }
        } else if m >= 3 {
            self.groups(best)?;
        }
        self.neighbors(n, m, changed)?;
        Some(m)
    }
}

pub fn failure(
    p: &Json,
    trace: &mut Vec<String>,
    rng: &mut Runner,
    values: &[Value],
) -> Option<String> {
    let mut xs = Vec::new();
    for v in values {
        let Value::Int(n) = *v else {
            return None;
        };
        xs.push(usize::try_from(n).ok()?);
    }
    for _ in 0..5 {
        trace.push(format!(
            r#"{{"phase":"unreported","choice_nodes":null,"draws":{xs:?},"verdict":"fail"}}"#
        ));
    }
    let mut search = Search {
        p,
        trace,
        rng,
        high: p.int("hi")? as usize,
        sized: p.get("sized") == Some(&Json::Bool(true)),
        seen: vec![xs.clone()],
    };
    let m = search.minimize(&xs)?;
    let best = empty(m);
    let mut draw = Draw {
        case: None,
        prefix: tape(&best),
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
        r#"{{"phase":"final","draws":{draws},"verdict":"fail","choice_nodes":[{nodes}]}}"#
    ));
    let blob = blob::encode(&draw.tape.values);
    Some(format!(
        r#"{{"status":"fail","draws":{draws},"blob":"{blob}"}}"#
    ))
}

#[test]
fn count_only_minima_and_replay() {
    use super::{generate, json, replay, verify};
    for m in 0..=10 {
        for sized in [true, false] {
            let program = json::parse(&format!(
                r#"{{"kind":"counted","lo":0,"hi":10,"sized":{sized},"fail_at":{m}}}"#
            ))
            .unwrap();
            let run = json::parse(&generate(&program, 733, 64).unwrap()).unwrap();
            let result = run.get("result").unwrap();
            assert_eq!(
                result.get("draws").unwrap().encode(),
                format!("{:?}", empty(m)).replace(" ", "")
            );
            let encoded = result.get("blob").unwrap().text().unwrap();
            assert_eq!(encoded, blob::encode(&tape(&empty(m))));
            let response = json::parse(&replay(&program, tape(&empty(m))).unwrap()).unwrap();
            assert!(verify::same(
                response.get("event").unwrap(),
                run.get("trace").unwrap().array().unwrap().last().unwrap()
            ));
        }
    }
    assert_eq!(
        blob::encode(&tape(&empty(6))),
        "AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs="
    );
}
