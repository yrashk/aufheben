// Scalar reductions in distance from the nearest point to zero. Compare
// implementations/rust/src/shrink.rs for the general, wide-domain schedule.
use super::{blob, verdict, Big, Draw, Json, Tape, Value};

struct Search<'a> {
    p: &'a Json,
    trace: &'a mut Vec<String>,
    origin: Big,
    sign: i64,
    low: i64,
    high: i64,
    best: i64,
    cache: Vec<(i64, bool)>,
}

fn rank(x: i64) -> Option<u64> {
    Some(aufheben::wide_rank(
        u32::try_from(x.unsigned_abs()).ok()?,
        x > 0,
    ))
}

#[derive(Clone, Copy)]
enum Mode {
    Reduce,
    Probe,
    Inspect,
}

impl Search<'_> {
    fn absolute(&self, x: i64) -> Value {
        self.origin
            .plus(&Big::from((self.sign * x) as i128))
            .value()
    }

    fn trial(&mut self, x: i64, mode: Mode) -> Option<bool> {
        if x == self.best {
            return Some(true);
        }
        if x < self.low || x > self.high {
            return Some(false);
        }
        let smaller = rank(x)? < rank(self.best)?;
        if !smaller && matches!(mode, Mode::Reduce) {
            return Some(false);
        }
        let eligible = smaller && !matches!(mode, Mode::Inspect);
        let fails = if let Some((_, v)) = self.cache.iter().find(|(n, _)| *n == x) {
            *v
        } else {
            let mut draw = single(self.absolute(x));
            let values = draw.draws(self.p)?;
            let outcome = verdict(self.p, &values, false)?;
            let fails = outcome == "fail";
            let accepted = eligible && fails;
            let nodes = draw.nodes.join(",");
            self.trace.push(format!(r#"{{"phase":"shrink","choice_nodes":[{nodes}],"draws":{values},"verdict":"{outcome}","accepted":{accepted}}}"#));
            self.cache.push((x, fails));
            fails
        };
        if aufheben::wide_improves(rank(x)?, rank(self.best)?, eligible && fails) {
            self.best = x;
            return Some(true);
        }
        Some(false)
    }

    fn magnitude(&mut self, n: i64) -> Option<bool> {
        Some(self.trial(n, Mode::Reduce)? || (n > 0 && self.trial(-n, Mode::Reduce)?))
    }

    fn steps(&mut self, candidate: impl Fn(i64) -> Option<i64>) -> Option<()> {
        let mut k = 1;
        while let Some(x) = candidate(k) {
            if !self.magnitude(x)? {
                break;
            }
            k = if k < 5 { k + 1 } else { k * 2 };
        }
        if k > 5 {
            let mut left = k / 2;
            while k - left > 1 {
                let mid = left + (k - left) / 2;
                if let Some(x) = candidate(mid) {
                    if self.magnitude(x)? {
                        left = mid;
                        continue;
                    }
                }
                k = mid;
            }
        }
        Some(())
    }

    fn minimize(&mut self) -> Option<()> {
        self.magnitude(0)?;
        self.magnitude(1)?;
        let n = self.best.abs();
        let width = 64 - n.leading_zeros() as i64;
        self.steps(|k| {
            if k < width {
                Some(n % (1 << (width - k)))
            } else {
                None
            }
        })?;
        let base = self.best.abs();
        if base > 255 {
            self.magnitude(base >> (56 - base.leading_zeros()))?;
            self.magnitude(base & 255)?;
        }
        while self.best != 0 {
            let before = self.best.abs();
            self.steps(|k| if k < 64 { Some(before >> k) } else { None })?;
            for div in [3, 5, 7, 10] {
                if self.best.abs() >= div {
                    self.magnitude(self.best.abs() / div)?;
                }
            }
            let mut rest = self.best.abs();
            for factor in 2..=1000 {
                if factor * factor > rest {
                    break;
                }
                if rest % factor == 0 {
                    if factor > 7 {
                        self.magnitude(self.best.abs() / factor)?;
                    }
                    while rest % factor == 0 {
                        rest /= factor;
                    }
                }
            }
            if rest > 7 {
                self.magnitude(self.best.abs() / rest)?;
            }
            for radix in [10, 2] {
                let x = self.best.abs();
                let mut power = radix;
                while power < x && x % power == 0 {
                    if (x / power) % radix != 0 {
                        self.magnitude(power)?;
                        break;
                    }
                    power *= radix;
                }
            }
            for step in [2, 1] {
                let x = self.best.abs();
                self.steps(|k| {
                    if step * k <= x {
                        Some(x - step * k)
                    } else {
                        None
                    }
                })?;
            }
            if self.best.abs() == before {
                break;
            }
        }
        let distance = self.best.abs();
        if distance > 255 {
            let width = 64 - distance.leading_zeros();
            let mut step = 1;
            let mut bits = 2u32;
            while bits < width {
                let prefix = distance >> (width - bits);
                if self.trial(self.best.signum() * prefix, Mode::Reduce)? {
                    break;
                }
                if bits >= 8 && bits.is_power_of_two() {
                    step = bits / 2;
                }
                bits += step;
            }
        }
        Some(())
    }

    fn neighbor(&mut self, x: i64, delta: i64) -> Option<()> {
        let paired = self.high.min(-self.low);
        let index = if x.abs() <= paired {
            rank(x)? as i64
        } else {
            paired + x.abs()
        };
        let i = index + delta;
        if i < 0 || i > self.high - self.low {
            return Some(());
        }
        let next = if i <= 2 * paired {
            if i % 2 == 1 {
                i / 2 + 1
            } else {
                -(i / 2)
            }
        } else if self.high > -self.low {
            i - paired
        } else {
            paired - i
        };
        self.trial(next, Mode::Probe)?;
        Some(())
    }

    fn run(&mut self) -> Option<()> {
        #[derive(Clone, Copy)]
        enum Pass {
            Zero,
            Positive,
            Magnitude,
            Bisect,
            Previous,
            Endpoint,
            Neighbors,
        }
        use Pass::*;
        let mut order = vec![
            Zero, Positive, Magnitude, Bisect, Previous, Endpoint, Neighbors,
        ];
        loop {
            let mut productive = Vec::new();
            let mut idle = Vec::new();
            for pass in order {
                let start = self.best;
                loop {
                    let old = self.best;
                    match pass {
                        Zero => {
                            self.trial(0, Mode::Reduce)?;
                        }
                        Positive => {
                            if old < 0 {
                                self.trial(-old, Mode::Reduce)?;
                            }
                        }
                        Magnitude => self.minimize()?,
                        Bisect | Previous => {
                            let mut left = 0;
                            while self.sign > 0 && self.best - left > 1 {
                                let mid = left + (self.best - left) / 2;
                                if !self.trial(mid, Mode::Reduce)? {
                                    left = mid;
                                }
                            }
                            if matches!(pass, Previous) && self.best == old {
                                self.trial(old - old.signum(), Mode::Inspect)?;
                            }
                        }
                        Endpoint => {
                            self.neighbor(old, 1)?;
                            let end = if self.high > -self.low {
                                self.high
                            } else {
                                self.low
                            };
                            self.trial(end, Mode::Probe)?;
                        }
                        Neighbors => {
                            for d in 1..=5 {
                                self.neighbor(old, d)?;
                                self.neighbor(old, -d)?;
                            }
                            break;
                        }
                    }
                    if self.best == old {
                        break;
                    }
                }
                if self.best == start {
                    idle.push(pass);
                } else {
                    productive.push(pass);
                }
            }
            if productive.is_empty() {
                return Some(());
            }
            productive.extend(idle);
            order = productive;
        }
    }
}

fn single(n: Value) -> Draw {
    Draw {
        case: None,
        tape: Tape::default(),
        prefix: vec![n],
        nodes: Vec::new(),
        remaining: 4096,
    }
}

pub fn failure(p: &Json, trace: &mut Vec<String>, initial: &Value) -> Option<String> {
    let lo = Big::get(p, "lo")?;
    let hi = Big::get(p, "hi")?;
    if lo > hi || hi.distance(&lo)? > u32::MAX as i64 {
        return None;
    }
    let origin = Big::default().clamp(lo.clone(), hi.clone());
    let sign = if hi < Big::default() { -1 } else { 1 };
    let best = Big::read(initial)?.distance(&origin)? * sign;
    let low = if sign < 0 { 0 } else { lo.distance(&origin)? };
    let high = if sign < 0 {
        hi.distance(&lo)?
    } else {
        hi.distance(&origin)?
    };
    for _ in 0..5 {
        let values = single(initial.clone()).draws(p)?;
        if verdict(p, &values, false)? != "fail" {
            return None;
        }
        trace.push(format!(
            r#"{{"phase":"unreported","draws":{values},"verdict":"fail","choice_nodes":null}}"#
        ));
    }
    let mut search = Search {
        p,
        trace,
        origin,
        sign,
        low,
        high,
        best,
        cache: vec![(best, true)],
    };
    search.run()?;
    let mut draw = single(search.absolute(search.best));
    let draws = draw.draws(p)?;
    if verdict(p, &draws, false)? != "fail" {
        return None;
    }
    let nodes = draw.nodes.join(",");
    let blob = blob::encode(&draw.tape.values);
    trace.push(format!(
        r#"{{"phase":"final","draws":{draws},"verdict":"fail","choice_nodes":[{nodes}]}}"#
    ));
    Some(format!(
        r#"{{"status":"fail","draws":{draws},"blob":"{blob}"}}"#
    ))
}

#[test]
fn generated_thresholds_shrink_and_replay() {
    use crate::{generate, json, replay, Runner};
    let mut runner = Runner::new(7623181, 128);
    for seed in 0..128 {
        let mut case = runner.next_case();
        let threshold = case.integer(0, 15).unwrap();
        let hi = case.integer(16, 64).unwrap();
        let p = json::parse(&format!(
            r#"{{"kind":"integer","lo":0,"hi":{hi},"fail_at":{threshold}}}"#
        ))
        .unwrap();
        let run = json::parse(&generate(&p, seed, 64).unwrap()).unwrap();
        let result = run.get("result").unwrap();
        assert_eq!(result.get("status").unwrap().text(), Some("fail"));
        let bytes = result.get("blob").unwrap().text().unwrap();
        let tape = blob::decode(bytes).unwrap();
        assert!(tape == vec![Value::Int(i64::from(threshold))]);
        let oracle = aufheben::threshold_minimum(0, hi as u32, threshold as u32).unwrap();
        assert!(tape == vec![Value::Int(i64::from(oracle))]);
        let replayed = json::parse(&replay(&p, tape).unwrap()).unwrap();
        assert!(crate::verify::same(
            replayed.get("event").unwrap(),
            run.get("trace").unwrap().array().unwrap().last().unwrap()
        ));
        let mut best = hi + 1;
        for event in run.get("trace").unwrap().array().unwrap() {
            let x = event.get("draws").unwrap().array().unwrap()[0]
                .number()
                .unwrap()
                .parse::<i32>()
                .unwrap();
            assert!(0 <= x && x <= hi);
            if event.get("accepted") == Some(&Json::Bool(true)) {
                assert!(x < best && x >= threshold);
                best = x;
            } else if event.get("phase").unwrap().text() == Some("generate") && x >= threshold {
                best = x;
            }
        }
        assert_eq!(best, threshold);
    }
}
