mod addresses;
mod blob;
mod collections;
mod counted;
mod deflate;
mod floats;
mod json;
mod leaves;
mod mutation;
mod shrink;
mod sized;
mod streams;
mod tree;
mod vector;
mod verify;
mod wide;
use aufheben::stream::{Case, Runner};
use json::Json;
use mutation::{shape, Bounds, Mutator, Tape, Value};
use std::io::{self, BufRead, Write};

struct Draw {
    case: Option<Case>,
    tape: Tape,
    prefix: Vec<Value>,
    nodes: Vec<String>,
    remaining: usize,
}

fn integer_json(x: i64) -> String {
    if x == i64::MIN {
        format!(r#"["integer","{x}"]"#)
    } else {
        x.to_string()
    }
}

impl Draw {
    fn integer(&mut self, lo: i64, hi: i64) -> Option<i64> {
        self.bounded(lo, hi, false)
    }

    fn bounded(&mut self, lo: i64, hi: i64, dependent: bool) -> Option<i64> {
        let span = self.tape.start("raw.int");
        if lo > hi {
            return None;
        }
        let x = match self.prefix.get(self.tape.values.len()) {
            Some(Value::Int(x)) if self.case.is_none() => aufheben::replay_i64(lo, hi, *x)?,
            _ if self.case.is_none() => return None,
            Some(Value::Int(x)) if lo <= *x && *x <= hi => *x,
            Some(_) => {
                let center = aufheben::project_i64(lo, hi, 0)?;
                if dependent {
                    center
                } else if center < hi {
                    center + 1
                } else {
                    center.saturating_sub(1).max(lo)
                }
            }
            None => self.case.as_mut()?.integer64(lo, hi)?,
        };
        Some(self.record_integer(lo, hi, x, span))
    }

    fn record_integer(&mut self, lo: i64, hi: i64, x: i64, span: (usize, usize)) -> i64 {
        self.tape.values.push(Value::Int(x));
        self.tape.bounds.push(Bounds::Int(lo as i128, hi as i128));
        self.tape.end(span);
        let (lo, hi, value) = (integer_json(lo), integer_json(hi), integer_json(x));
        self.nodes.push(format!(r#"{{"type":"integer","value":{value},"was_forced":false,"constraints":{{"min_value":{lo},"max_value":{hi},"weights":null,"shrink_towards":0}}}}"#));
        x
    }

    fn flag(&mut self, p: f64, x: bool, forced: bool) -> bool {
        self.tape.values.push(Value::Flag(x));
        self.tape.bounds.push(Bounds::Flag(p));
        self.nodes.push(format!(
            r#"{{"type":"boolean","value":{x},"was_forced":{forced},"constraints":{{"p":{p:?}}}}}"#
        ));
        x
    }

    fn value(&mut self, p: &Json) -> Option<String> {
        let group = self.tape.start(&shape(p)?);
        let value = self.inner(p)?;
        self.tape.end(group);
        Some(value)
    }
    fn inner(&mut self, p: &Json) -> Option<String> {
        self.remaining = self.remaining.checked_sub(1)?;
        let kind = p.get("kind")?.text()?;
        match kind {
            "ipv4" | "ipv6" | "uuid" => {
                self.tape.internal_fields = true;
                let value = self.address(p, kind);
                self.tape.internal_fields = false;
                value
            }
            "float" => self.float(p),
            "binary" | "text" | "characters" => self.sized(p, kind),
            "boolean" | "weighted" => {
                let prob = if kind == "boolean" {
                    0.5
                } else {
                    p.get("p")?.number()?.parse().ok()?
                };
                let group = self.tape.start("boolean");
                let raw = self.tape.start("raw.bool");
                if !(0.0 <= prob && prob <= 1.0) {
                    return None;
                }
                let b = match self.prefix.get(self.tape.values.len()) {
                    Some(Value::Flag(b)) if self.case.is_none() => {
                        aufheben::replay_flag(prob == 0.0 || prob == 1.0, prob == 1.0, *b)?
                    }
                    _ if self.case.is_none() => return None,
                    Some(Value::Flag(b)) if prob > 0.0 && prob < 1.0 => *b,
                    Some(_) => prob != 0.0,
                    None => self.case.as_mut()?.boolean(prob)?,
                };
                self.flag(prob, b, prob == 0.0 || prob == 1.0);
                self.tape.end(raw);
                self.tape.end(group);
                Some(b.to_string())
            }
            "integer"
                if p.only(&[
                    "kind",
                    "lo",
                    "hi",
                    "fail_at",
                    "fail_through",
                    "multiple_of",
                    "even_only",
                    "suppress_filter",
                ]) =>
            {
                Some(wide::wire(self.wide(
                    wide::int(p, "lo")?,
                    wide::int(p, "hi")?,
                    false,
                )?))
            }
            "affine"
                if p.only(&[
                    "kind",
                    "lo",
                    "hi",
                    "scale",
                    "offset",
                    "fail_at",
                    "fail_through",
                    "multiple_of",
                    "even_only",
                    "suppress_filter",
                ]) =>
            {
                let group = self.tape.start("integer");
                let x = self.integer(p.int("lo")?, p.int("hi")?)?;
                self.tape.end(group);
                Some(integer_json(
                    x.checked_mul(p.int("scale")?)?
                        .checked_add(p.int("offset")?)?,
                ))
            }
            "constant" => Some(p.get("value")?.encode()),
            "sample" | "branch" => {
                let a = p
                    .get(if kind == "sample" { "values" } else { "parts" })?
                    .array()?;
                let i = self.integer(0, i64::try_from(a.len()).ok()? - 1)?;
                let child = a.get(i as usize)?;
                if kind == "sample" {
                    Some(child.encode())
                } else {
                    self.value(child)
                }
            }
            "tuple" => {
                let mut values = Vec::new();
                for child in p.get("parts")?.array()? {
                    values.push(self.value(child)?);
                }
                Some(format!("[{}]", values.join(",")))
            }
            "sequence" | "list"
                if self.case.is_none()
                    || (kind == "list"
                        && p.only(&[
                            "kind",
                            "lo",
                            "hi",
                            "minimum",
                            "maximum",
                            "fail_at",
                            "fail_through",
                        ]))
                    || p.only(&["kind", "lo", "hi", "minimum", "maximum", "element"]) =>
            {
                let min = p.int("minimum")?;
                let max = p.int("maximum")?;
                if min < 0 || max < min || max > 1024 {
                    return None;
                }
                let prob = 1.0 - 1.0 / (2.0 + (min.max(5) as f64).min((max - min) as f64 / 2.0));
                let mut values = Vec::new();
                for i in 0..=max {
                    if !self.more(min, max, i, prob)? {
                        break;
                    }
                    values.push(if kind == "sequence" {
                        self.value(p.get("element")?)?
                    } else {
                        self.remaining = self.remaining.checked_sub(1)?;
                        integer_json(self.integer(p.int("lo")?, p.int("hi")?)?)
                    });
                }
                Some(format!("[{}]", values.join(",")))
            }
            _ => None,
        }
    }

    fn counted_integer(&mut self, high: i64) -> Option<i64> {
        let group = self.tape.start("integer");
        let x = self.integer(0, high)?;
        self.tape.end(group);
        Some(x)
    }

    fn draws(&mut self, p: &Json) -> Option<String> {
        if p.get("kind")?.text()? == "streams" {
            let (values, complete) = streams::execute(self, p)?;
            if !complete {
                return None;
            }
            Some(values)
        } else if p.get("kind")?.text()? == "counted" {
            let high = p.int("hi")?;
            if p.int("lo")? != 0 || high < 0 || high > 65 {
                return None;
            }
            let n = self.counted_integer(high)?;
            let sized = p.get("sized") == Some(&Json::Bool(true));
            let limit = aufheben::element_bound(high as u32, n as u32, sized);
            let mut values = vec![n.to_string()];
            for _ in 0..n {
                values.push(self.counted_integer(limit as i64)?.to_string());
            }
            Some(format!("[{}]", values.join(",")))
        } else if p.get("kind")?.text()? == "dependent" {
            let lo = wide::int(p, "lo")?;
            let hi = wide::int(p, "hi")?;
            let a = self.wide(lo, hi, false)?;
            let b = self.wide(lo, hi, false)?;
            let c = self.wide(a.min(b), a.max(b), true)?;
            Some(format!(
                "[{},{},{}]",
                wide::wire(a),
                wide::wire(b),
                wide::wire(c)
            ))
        } else {
            Some(format!("[{}]", self.value(p)?))
        }
    }
}

fn generate(p: &Json, seed: u64, budget: usize) -> Option<String> {
    if budget == 0 || budget > 10000 {
        return None;
    }
    let mut runner = Runner::new(seed, budget);
    let mut trace = Vec::new();
    let mut mutations = Mutator::default();
    let mut valid = 0;
    let mut rejected = 0;
    let mut result = String::from(r#"{"status":"pass"}"#);
    while valid < budget {
        let prefix = mutations.prefix(&mut runner);
        let source = prefix.is_none() && valid >= 9;
        let mut draw = Draw {
            case: Some(runner.next_case()),
            tape: Tape::default(),
            prefix: prefix.unwrap_or_default(),
            nodes: Vec::new(),
            remaining: 4096,
        };
        let completed = draw.callback(p)?;
        let empty = draw.nodes.is_empty();
        let (values, outcome) = if let Some(values) = completed {
            let outcome = verdict(p, &values, false)?;
            (values, outcome)
        } else {
            ("[]".to_string(), "interrupted")
        };
        let nodes = draw.nodes.join(",");
        trace.push(format!(r#"{{"phase":"generate","verdict":"{outcome}","draws":{values},"choice_nodes":[{nodes}]}}"#));
        match outcome {
            "reject" | "interrupted" => {
                rejected += 1;
                if valid < 10
                    && rejected >= 50
                    && p.get("suppress_filter") != Some(&Json::Bool(true))
                {
                    result = String::from(r#"{"status":"health_check","check":"filter_too_much"}"#);
                    break;
                }
                if rejected > 458 + 100 * valid {
                    if valid == 0 {
                        result = String::from(r#"{"status":"unsatisfiable"}"#);
                    }
                    break;
                }
            }
            "fail" => {
                if p.get("kind")?.text()? == "streams" {
                    result = streams::failure(p, &mut trace, &draw.tape.values)?;
                    break;
                }
                if p.get("kind")?.text()? == "list" {
                    result = vector::failure(p, &mut trace, &mut runner, &draw.tape.values)?;
                    break;
                }
                if p.get("kind")?.text()? == "counted" {
                    result = counted::failure(p, &mut trace, &mut runner, &draw.tape.values)?;
                    break;
                }
                let [Value::Int(initial)] = draw.tape.values.as_slice() else {
                    return None;
                };
                result = shrink::failure(p, &mut trace, *initial)?;
                break;
            }
            _ => {
                if empty {
                    break;
                }
                valid += 1;
            }
        }
        mutations.remember(draw.tape, source && outcome == "pass");
    }
    Some(format!(
        r#"{{"trace":[{}],"result":{result}}}"#,
        trace.join(",")
    ))
}

fn request(line: &str) -> Option<String> {
    let req = json::parse(line)?;
    if req.get("op").and_then(Json::text) == Some("replay") {
        return replay(req.get("program")?, blob::decode(req.get("blob")?.text()?)?);
    }
    if !req.only(&["program", "seed", "budget"]) {
        return None;
    }
    generate(
        req.get("program")?,
        req.get("seed")?.number()?.parse().ok()?,
        req.get("budget")?.number()?.parse().ok()?,
    )
}

fn main() {
    if std::env::args().nth(1).as_deref() == Some("--verify") {
        return verify::stdin();
    }
    let mut out = io::stdout().lock();
    for line in io::stdin().lock().lines() {
        let Ok(line) = line else { break };
        let response = request(&line)
            .unwrap_or_else(|| r#"{"error":"invalid or unsupported request"}"#.into());
        if writeln!(out, "{response}").is_err() || out.flush().is_err() {
            break;
        }
    }
}

#[test]
fn isolated_requests() {
    let line = r#"{"program":{"kind":"integer","lo":-100,"hi":-1},"seed":0,"budget":2}"#;
    let a = request(line).unwrap();
    assert!(a.contains("\"draws\":[-22]"));
    assert!(request("{}").is_none());
    assert_eq!(request(line), Some(a));
}

// Reduced from the pre-mutation differential run in witnesses/.
#[test]
fn tenth_case_supplies_copy_candidates() {
    let p = json::parse(r#"{"kind":"dependent","lo":0,"hi":1}"#).unwrap();
    let result = generate(&p, 15755400392279383411, 11).unwrap();
    let obj = json::parse(&result).unwrap();
    let last = &obj.get("trace").unwrap().array().unwrap()[10];
    assert_eq!(last.get("draws").unwrap().encode(), "[0,0,0]");
}

fn verdict(p: &Json, draws: &str, replay: bool) -> Option<&'static str> {
    let kind = p.get("kind")?.text()?;
    if !matches!(kind, "integer" | "list" | "affine" | "counted" | "streams") {
        return Some(if replay { "fail" } else { "pass" });
    }
    if kind == "integer" && (p.int("lo").is_none() || p.int("hi").is_none()) {
        return wide::verdict(p, draws, replay);
    }
    let fields = json::parse(draws)?;
    let all = fields.array()?;
    if kind == "list" && p.get("fail_at").is_none() && !replay {
        return Some("pass");
    }
    let n = if kind == "streams" {
        let mut sum = 0i64;
        for x in all {
            let value = match x {
                Json::Bool(b) => i64::from(*b),
                _ => x.number()?.parse().ok()?,
            };
            sum = sum.checked_add(value)?;
        }
        sum
    } else if kind == "list" {
        let mut sum = 0i64;
        for item in all.first()?.array()? {
            sum = sum.checked_add(item.number()?.parse().ok()?)?;
        }
        sum
    } else {
        all.first()?.number()?.parse().ok()?
    };
    if p.get("even_only") == Some(&Json::Bool(true)) && n % 2 != 0 {
        return Some("reject");
    }
    if let Some(m) = p.get("multiple_of") {
        if n.checked_rem(m.number()?.parse().ok()?)? != 0 {
            return Some("reject");
        }
    }
    if let Some(min) = p.get("fail_at") {
        let lower = min.number()?.parse().ok()?;
        let upper = match p.get("fail_through") {
            Some(x) => x.number()?.parse().ok()?,
            None => i64::MAX,
        };
        Some(if aufheben::fails_window(lower, upper, n) {
            "fail"
        } else {
            "pass"
        })
    } else if replay {
        None
    } else {
        Some("pass")
    }
}

fn replay(p: &Json, prefix: Vec<Value>) -> Option<String> {
    let mut draw = Draw {
        case: None,
        tape: Tape::default(),
        prefix,
        nodes: Vec::new(),
        remaining: 4096,
    };
    let draws = draw.callback(p)??;
    let outcome = verdict(p, &draws, true)?;
    if outcome == "reject" {
        return None;
    }
    let blob = blob::encode(&draw.tape.values);
    let nodes = draw.nodes.join(",");
    Some(format!(
        r#"{{"event":{{"phase":"final","verdict":"{outcome}","draws":{draws},"choice_nodes":[{nodes}]}},"blob":"{blob}"}}"#
    ))
}

#[test]
fn strict_replay() {
    let p = json::parse(r#"{"kind":"integer","lo":-2,"hi":3,"fail_at":3}"#).unwrap();
    for bad in [
        vec![],
        vec![Value::Flag(false)],
        vec![Value::Int(4)],
        vec![Value::Int(-3)],
    ] {
        assert!(replay(&p, bad).is_none());
    }
    let response = replay(&p, vec![Value::Int(3), Value::Int(5)]).unwrap();
    assert!(response.contains("AAEAAAAACgEAAAAD"));
    assert!(replay(&p, vec![Value::Int(-2)])
        .unwrap()
        .contains("\"pass\""));
    let flags = json::parse(
        r#"{"kind":"sequence","element":{"kind":"weighted","p":1.0},"minimum":1,"maximum":2}"#,
    )
    .unwrap();
    assert!(replay(
        &flags,
        vec![Value::Flag(false), Value::Flag(true), Value::Flag(false)]
    )
    .is_some());
    for bits in [[true, false, false], [true, true, true]] {
        assert!(replay(&flags, bits.into_iter().map(Value::Flag).collect()).is_none());
    }
    assert!(replay(
        &flags,
        vec![Value::Flag(true), Value::Flag(true), Value::Flag(false)]
    )
    .is_some());
}

#[test]
fn replay_preserves_values_across_signed_boundaries() {
    for (lo, hi, x) in [
        (2147483647i64, 2147483658i64, 2147483648i64),
        (-2147483653, -2147483635, -2147483649),
        (i64::MIN, i64::MIN + 1, i64::MIN),
    ] {
        let lower = integer_json(lo);
        let upper = integer_json(hi);
        let program = json::parse(&format!(
            r#"{{"kind":"integer","lo":{lower},"hi":{upper},"fail_at":{lower}}}"#
        ))
        .unwrap();
        let tape = blob::encode(&[Value::Int(x)]);
        let input = blob::uncompressed(&[Value::Int(x)]);
        let event = replay(&program, blob::decode(&input).unwrap()).unwrap();
        let response = json::parse(&event).unwrap();
        assert_eq!(response.get("blob").unwrap().text(), Some(tape.as_str()));
        assert_eq!(
            response
                .get("event")
                .unwrap()
                .get("draws")
                .unwrap()
                .encode(),
            format!("[{}]", integer_json(x))
        );
        assert!(replay(&program, vec![Value::Int(hi + 1)]).is_none());
    }
}

#[test]
fn final_list_rebuilds_only_forced_slots() {
    use Value::{Flag, Int};
    let p = json::parse(r#"{"kind":"list","lo":0,"hi":1,"minimum":1,"maximum":2,"fail_at":1}"#)
        .unwrap();
    let canonical = replay(
        &p,
        vec![Flag(true), Int(1), Flag(true), Int(1), Flag(false)],
    )
    .unwrap();
    for first in [Flag(true), Flag(false), Int(2)] {
        for last in [Some(Flag(true)), Some(Flag(false)), Some(Int(2)), None] {
            let mut prefix = vec![first.clone(), Int(1), Flag(true), Int(1)];
            if let Some(marker) = last {
                prefix.push(marker);
            }
            assert_eq!(replay(&p, prefix).as_ref(), Some(&canonical));
        }
        assert!(replay(&p, vec![first.clone(), Int(1)]).is_none());
        assert!(replay(&p, vec![first.clone(), Int(1), Int(1)]).is_none());
        assert!(replay(&p, vec![first, Int(2), Flag(false)]).is_none());
    }
}

#[test]
fn counted_size_and_prefix_replay() {
    use Value::{Flag, Int};
    let p = json::parse(r#"{"kind":"counted","lo":0,"hi":5,"sized":true,"fail_at":2}"#).unwrap();
    let two = replay(&p, vec![Int(2), Int(2), Int(0)]).unwrap();
    assert!(two.contains("\"draws\":[2,2,0]"));
    assert_eq!(replay(&p, vec![Int(2), Int(2), Int(0), Int(4)]), Some(two));
    assert!(replay(&p, vec![Int(2), Int(3), Int(0)]).is_none());
    assert!(replay(&p, vec![Int(2), Int(1)]).is_none());
    assert!(replay(&p, vec![Int(1), Flag(false)]).is_none());
    assert!(replay(&p, vec![Int(0)])
        .unwrap()
        .contains("\"verdict\":\"pass\""));
}

#[test]
fn forced_and_fair_share_the_copy_group() {
    let p =
        json::parse(r#"{"kind":"tuple","parts":[{"kind":"weighted","p":0.0},{"kind":"weighted","p":0.0},{"kind":"boolean"}]}"#)
            .unwrap();
    let run = json::parse(&generate(&p, 4, 11).unwrap()).unwrap();
    let copied = &run.get("trace").unwrap().array().unwrap()[10];
    assert_eq!(
        copied.get("draws").unwrap().encode(),
        "[[false,false,false]]"
    );
}
