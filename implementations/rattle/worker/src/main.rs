mod json;
mod mutation;
use aufheben::stream::{Case, Runner};
use json::Json;
use mutation::{shape, Bounds, Mutator, Tape, Value};
use std::io::{self, BufRead, Write};

struct Draw {
    case: Case,
    tape: Tape,
    prefix: Vec<Value>,
    nodes: Vec<String>,
    remaining: usize,
}

impl Draw {
    fn integer(&mut self, lo: i32, hi: i32) -> Option<i32> {
        self.bounded(lo, hi, false)
    }

    fn bounded(&mut self, lo: i32, hi: i32, dependent: bool) -> Option<i32> {
        let span = self.tape.start("raw.int");
        if lo < -255 || hi > 255 || lo > hi || hi - lo >= 256 {
            return None;
        }
        let x = match self.prefix.get(self.tape.values.len()) {
            Some(Value::Int(x)) if lo <= *x && *x <= hi => *x,
            Some(_) => {
                let center = aufheben::simplest(lo, hi);
                if dependent {
                    center
                } else if center < hi {
                    center + 1
                } else {
                    (center - 1).max(lo)
                }
            }
            None => self.case.integer(lo, hi)?,
        };
        self.tape.values.push(Value::Int(x));
        self.tape.bounds.push(Bounds::Int(lo, hi));
        self.tape.end(span);
        self.nodes.push(format!(r#"{{"type":"integer","value":{x},"was_forced":false,"constraints":{{"min_value":{lo},"max_value":{hi},"weights":null,"shrink_towards":0}}}}"#));
        Some(x)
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
            "boolean" | "weighted" => {
                let prob = if kind == "boolean" {
                    0.5
                } else {
                    p.get("p")?.number()?.parse().ok()?
                };
                let group = self.tape.start("boolean");
                let raw = self.tape.start("raw.bool");
                let b = match self.prefix.get(self.tape.values.len()) {
                    Some(Value::Flag(b)) if prob > 0.0 && prob < 1.0 => *b,
                    Some(_) => prob != 0.0,
                    None => self.case.boolean(prob)?,
                };
                self.flag(prob, b, prob == 0.0 || prob == 1.0);
                self.tape.end(raw);
                self.tape.end(group);
                Some(b.to_string())
            }
            "integer" if p.only(&["kind", "lo", "hi"]) => {
                Some(self.integer(p.int("lo")?, p.int("hi")?)?.to_string())
            }
            "affine" if p.only(&["kind", "lo", "hi", "scale", "offset"]) => {
                let group = self.tape.start("integer");
                let x = self.integer(p.int("lo")?, p.int("hi")?)?;
                self.tape.end(group);
                Some(
                    x.checked_mul(p.int("scale")?)?
                        .checked_add(p.int("offset")?)?
                        .to_string(),
                )
            }
            "constant" => Some(p.get("value")?.encode()),
            "sample" | "branch" => {
                let a = p
                    .get(if kind == "sample" { "values" } else { "parts" })?
                    .array()?;
                let i = self.integer(0, i32::try_from(a.len()).ok()? - 1)?;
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
                if p.only(&["kind", "lo", "hi", "minimum", "maximum", "element"]) =>
            {
                let min = p.int("minimum")?;
                let max = p.int("maximum")?;
                if min < 0 || max < min || max > 1024 {
                    return None;
                }
                let prob = 1.0 - 1.0 / (2.0 + (min.max(5) as f64).min((max - min) as f64 / 2.0));
                let mut values = Vec::new();
                for i in 0..=max {
                    if min != max {
                        let forced = i < min || i == max;
                        let more = if forced {
                            i < min
                        } else {
                            match self.prefix.get(self.tape.values.len()) {
                                Some(Value::Flag(b)) => *b,
                                Some(_) => true,
                                None => self.case.continuation(prob),
                            }
                        };
                        if !self.flag(prob, more, forced) {
                            break;
                        }
                    } else if i == max {
                        break;
                    }
                    values.push(if kind == "sequence" {
                        self.value(p.get("element")?)?
                    } else {
                        self.remaining = self.remaining.checked_sub(1)?;
                        self.integer(p.int("lo")?, p.int("hi")?)?.to_string()
                    });
                }
                Some(format!("[{}]", values.join(",")))
            }
            _ => None,
        }
    }

    fn draws(&mut self, p: &Json) -> Option<String> {
        if p.get("kind")?.text()? == "dependent" {
            let lo = p.int("lo")?;
            let hi = p.int("hi")?;
            let a = self.integer(lo, hi)?;
            let b = self.integer(lo, hi)?;
            let c = self.bounded(a.min(b), a.max(b), true)?;
            Some(format!("[{a},{b},{c}]"))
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
    for index in 0..budget {
        let prefix = mutations.prefix(&mut runner);
        let source = prefix.is_none() && index >= 9;
        let mut draw = Draw {
            case: runner.next_case(),
            tape: Tape::default(),
            prefix: prefix.unwrap_or_default(),
            nodes: Vec::new(),
            remaining: 4096,
        };
        let values = draw.draws(p)?;
        let empty = draw.nodes.is_empty();
        mutations.remember(draw.tape, source);
        let nodes = draw.nodes.join(",");
        trace.push(format!(
            r#"{{"phase":"generate","verdict":"pass","draws":{values},"choice_nodes":[{nodes}]}}"#
        ));
        if empty {
            break;
        }
    }
    Some(format!(
        r#"{{"trace":[{}],"result":{{"status":"pass"}}}}"#,
        trace.join(",")
    ))
}

fn request(line: &str) -> Option<String> {
    let req = json::parse(line)?;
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
