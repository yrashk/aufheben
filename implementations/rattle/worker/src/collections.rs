// Keep failed attempts on the tape. Only completed callbacks contribute
// to the budget. The outer Option signals malformed or unsupported input.
use super::{integer_json, Draw, Json, Value};

fn sizes(p: &Json) -> Option<(i64, i64)> {
    let (a, b) = (p.int("minimum")?, p.int("maximum")?);
    if a < 0 || b < a || b > 1024 {
        None
    } else {
        Some((a, b))
    }
}

fn probability(min: i64, max: i64) -> f64 {
    1.0 - 1.0 / (2.0 + (min.max(5) as f64).min((max - min) as f64 / 2.0))
}

impl Draw {
    pub(super) fn more(&mut self, min: i64, max: i64, i: i64, prob: f64) -> Option<bool> {
        if min == max {
            return Some(i < max);
        }
        let forced = i < min || i == max;
        let slot = self.prefix.get(self.tape.values.len());
        let marker = if self.case.is_none() {
            let supplied = if let Some(Value::Flag(b)) = slot {
                Some(*b)
            } else {
                None
            };
            aufheben::final_marker(min as u32, max as u32, i as u32, supplied)?
        } else if forced {
            i < min
        } else {
            match slot {
                Some(Value::Flag(b)) => *b,
                Some(_) => true,
                None => self.case.as_mut()?.continuation(prob),
            }
        };
        Some(self.flag(prob, marker, forced))
    }

    pub(super) fn element(&mut self, p: &Json) -> Option<i64> {
        let span = self.tape.start("integer");
        let x = self.integer(p.int("lo")?, p.int("hi")?)?;
        self.tape.end(span);
        Some(x)
    }

    fn fair(&mut self) -> Option<bool> {
        let outer = self.tape.start("boolean");
        let raw = self.tape.start("raw.bool");
        let x = match self.prefix.get(self.tape.values.len()) {
            Some(Value::Flag(b)) => *b,
            Some(_) if self.case.is_some() => true,
            Some(_) => return None,
            None => self.case.as_mut()?.boolean(0.5)?,
        };
        self.flag(0.5, x, false);
        self.tape.end(raw);
        self.tape.end(outer);
        Some(x)
    }

    fn selection(&mut self, p: &Json, kind: &str) -> Option<String> {
        let values = p.get("values")?.array()?;
        if values.len() > 4096 {
            return None;
        }
        let size = values.len() as i64;
        let (min, requested) = if kind == "permutation" {
            (size, size)
        } else {
            sizes(p)?
        };
        let max = requested.min(size);
        if min > max {
            return None;
        }
        if kind == "dict" {
            for (i, key) in values.iter().enumerate() {
                key.text()?;
                if values[..i].contains(key) {
                    return None;
                }
            }
        }
        let mut remaining: Vec<_> = (0..values.len()).collect();
        let mut indices = Vec::new();
        let mut entries = Vec::new();
        let prob = probability(min, max);
        while !remaining.is_empty() && self.more(min, max, indices.len() as i64, prob)? {
            let last = aufheben::selector_maximum(size as u32, indices.len() as u32)?;
            let index = self.integer(0, last as i64)? as usize;
            let selected = remaining.remove(index);
            indices.push(selected);
            if kind == "dict" {
                entries.push((
                    values[selected].text()?.to_string(),
                    Json::Bool(self.fair()?),
                ));
            }
        }
        if kind == "dict" {
            return Some(Json::Object(entries).encode());
        }
        if kind == "subsequence" {
            indices.sort_unstable();
        }
        Some(Json::Array(indices.into_iter().map(|i| values[i].clone()).collect()).encode())
    }

    fn distinct(&mut self, p: &Json, sort: bool) -> Option<Option<String>> {
        let (min, max) = sizes(p)?;
        if aufheben::cardinality64(p.int("lo")?, p.int("hi")?) < min as u128 {
            return None;
        }
        let mut values = Vec::new();
        let mut retries = 0;
        let prob = probability(min, max);
        loop {
            let n = values.len() as i64;
            let exhausted = aufheben::retries_exhausted(n as u32, retries);
            if exhausted && n < min {
                return Some(None);
            }
            // A variable collection still consumes its final marker when
            // exhaustion makes the effective maximum equal to the minimum.
            if exhausted {
                if min != max {
                    self.flag(prob, false, true);
                }
                break;
            }
            if !self.more(min, max, n, prob)? {
                break;
            }
            let x = self.element(p)?;
            if values.contains(&x) {
                retries += 1;
            } else {
                values.push(x);
            }
        }
        if sort {
            values.sort_unstable();
        }
        let items = values
            .into_iter()
            .map(integer_json)
            .collect::<Vec<_>>()
            .join(",");
        Some(Some(if sort {
            format!(r#"["set",[{items}]]"#)
        } else {
            format!("[{items}]")
        }))
    }

    pub(super) fn callback(&mut self, p: &Json) -> Option<Option<String>> {
        let kind = p.get("kind")?.text()?;
        let value = match kind {
            "tree" => return self.tree(p),
            "permutation" | "subsequence" | "dict" => self.selection(p, kind)?,
            "set" | "unique" => match self.distinct(p, kind == "set")? {
                Some(x) => x,
                None => return Some(None),
            },
            "flatmap" => {
                if p.int("lo")? < 0 || p.int("hi")? > 1024 {
                    return None;
                }
                let n = self.element(p)?;
                let mut flags = Vec::new();
                for _ in 0..n {
                    flags.push(self.fair()?.to_string());
                }
                format!("[{n},[{}]]", flags.join(","))
            }
            "filter" => {
                let divisor = p.int("divisor")?;
                if divisor <= 0 {
                    return None;
                }
                for _ in 0..3 {
                    let attempt = self.tape.start("attempt");
                    let x = self.element(p)?;
                    self.tape.end(attempt);
                    if x % divisor != 0 {
                        return Some(Some(format!("[{}]", integer_json(x))));
                    }
                }
                return Some(None);
            }
            _ => return Some(Some(self.draws(p)?)),
        };
        Some(Some(format!("[{value}]")))
    }
}

#[test]
fn exhausted_variable_selection_still_reports_its_stop() {
    use super::{generate, json};
    let p = json::parse(r#"{"kind":"unique","lo":0,"hi":0,"minimum":1,"maximum":2}"#).unwrap();
    let r = json::parse(&generate(&p, 485356625300729416, 1).unwrap()).unwrap();
    let nodes = r.get("trace").unwrap().array().unwrap()[0]
        .get("choice_nodes")
        .unwrap()
        .array()
        .unwrap();
    assert_eq!(nodes.len(), 11);
    assert_eq!(nodes[10].get("was_forced"), Some(&Json::Bool(true)));
    assert_eq!(nodes[10].get("value"), Some(&Json::Bool(false)));
}
