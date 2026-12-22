use hegel::{generators as gs, Database, Generator, HealthCheck, Hegel, Phase, Settings, Verbosity};
use num_bigint::BigInt;
use serde_json::{Value, json};
use std::io::{self, BufRead};
use std::panic::{catch_unwind, AssertUnwindSafe};

// Forward the underlying generator's span. A map just for serialization
// would add a mutation candidate for each node.
struct Leaf<G>(G);
impl<G: Generator<i64>> Generator<Value> for Leaf<G> {
    fn label(&self) -> u64 { self.0.label() }
    fn do_draw(&self, tc: &hegel::TestCase) -> Value { self.0.do_draw(tc).into() }
}

struct Pair<G>(G);
impl<G: Generator<(Value, Value)>> Generator<Value> for Pair<G> {
    fn label(&self) -> u64 { self.0.label() }
    fn do_draw(&self, tc: &hegel::TestCase) -> Value {
        let (a, b) = self.0.do_draw(tc);
        Value::Array(vec![a, b])
    }
}

// Use the oracle's tagged encoding only at the adapter boundary.
fn integer(v: &Value) -> BigInt {
    if v[0] == "integer" {
        v[1].as_str().unwrap().parse().unwrap()
    } else {
        BigInt::from(v.as_i64().unwrap())
    }
}

fn encode_integer(x: &BigInt) -> Value {
    match i64::try_from(x) {
        Ok(n) if n != i64::MIN => json!(n),
        _ => json!(["integer", x.to_string()]),
    }
}

fn check(request: Value) -> Value {
    let p = &request["program"];
    let mut settings = Settings::new()
        .test_cases(request["budget"].as_u64().unwrap())
        .seed(request["seed"].as_u64())
        .database(Database::Disabled)
        .derandomize(false)
        .stop_on_first_failure(true)
        .report_multiple_failures(false)
        .print_blob(false)
        .verbosity(Verbosity::Quiet)
        .phases([Phase::Generate, Phase::Shrink]);
    if (p["kind"] == "streams" && p["shrink"] != true)
        || (p["kind"] == "counted" && p["shrink"] == false) {
        settings = settings.phases([Phase::Generate]);
    }
    if p["suppress_filter"] == true {
        settings = settings.suppress_health_check([HealthCheck::FilterTooMuch]);
    }
    let mut events = vec![];
    let runner = Hegel::new(|tc| {
        events.push(json!({"draws":[], "verdict":"interrupted"}));
        let event = events.last_mut().unwrap();
        let i = |key: &str| p[key].as_i64().unwrap();
        let ints = |lo, hi| gs::integers::<i64>().min_value(lo).max_value(hi);
        let gen_int = || ints(i("lo"), i("hi"));
        if p["kind"] == "streams" {
            let mut children: Vec<hegel::TestCase> = vec![];
            let mut sum = BigInt::from(0);
            for step in p["steps"].as_array().unwrap() {
                let source = step[1].as_u64().unwrap() as usize;
                let stream = if source == 0 { &tc } else { &children[source - 1] };
                let draw = match step[0].as_str().unwrap() {
                    "clone" => {
                        children.push(stream.clone());
                        continue;
                    }
                    "int" => {
                        let (lo, hi) = if step[2].is_null() {
                            (integer(&p["lo"]), integer(&p["hi"]))
                        } else {
                            (integer(&step[2]), integer(&step[3]))
                        };
                        let x = if let (Ok(a), Ok(b)) = (i64::try_from(&lo), i64::try_from(&hi)) {
                            BigInt::from(stream.draw(ints(a, b)))
                        } else if let (Ok(a), Ok(b)) = (i128::try_from(&lo), i128::try_from(&hi)) {
                            BigInt::from(stream.draw(gs::integers::<i128>().min_value(a).max_value(b)))
                        } else {
                            let a = u128::try_from(lo).unwrap();
                            let b = u128::try_from(hi).unwrap();
                            BigInt::from(stream.draw(gs::integers::<u128>().min_value(a).max_value(b)))
                        };
                        sum += &x;
                        encode_integer(&x)
                    }
                    "boolean" => {
                        let x = stream.draw(gs::booleans());
                        sum += i64::from(x);
                        json!(x)
                    }
                    _ => unreachable!(),
                };
                event["draws"].as_array_mut().unwrap().push(draw);
            }
            if !p["fail_at"].is_null() && integer(&p["fail_at"]) <= sum
                && (p["fail_through"].is_null() || sum <= integer(&p["fail_through"])) {
                event["verdict"] = json!("fail");
                panic!("baseline counterexample");
            }
            event["verdict"] = json!("pass");
            return;
        }
        let draws = match p["kind"].as_str().unwrap() {
            // F49 negative control. Converting with map changes mutation spans.
            "tree-mapped" => {
                let tree = gs::recursive(gen_int().map(Value::from), |child| {
                    hegel::tuples!(child.clone(), child)
                        .map(|(a, b)| Value::Array(vec![a, b]))
                }).max_depth(i("depth") as usize).max_leaves(i("leaves") as usize);
                json!([tc.draw_silent(tree)])
            }
            "tree" => {
                let tree = gs::recursive(Leaf(gen_int()), |child| {
                    Pair(hegel::tuples!(child.clone(), child))
                }).max_depth(i("depth") as usize).max_leaves(i("leaves") as usize);
                json!([tc.draw_silent(tree)])
            }
            "boolean" => json!([tc.draw(gs::booleans())]),
            "weighted" => json!([tc.draw(gs::weighted_booleans(p["p"].as_f64().unwrap()))]),
            "integer" if p["hi"].as_i64().is_none() => {
                let unsigned = gs::integers::<u64>()
                    .min_value(p["lo"].as_u64().unwrap())
                    .max_value(p["hi"].as_u64().unwrap());
                json!([tc.draw(unsigned)])
            }
            "integer" => json!([tc.draw(gen_int())]),
            "affine" => {
                let (scale, offset) = (i("scale"), i("offset"));
                json!([tc.draw(gen_int().map(move |v| v * scale + offset))])
            }
            "list" => json!([tc.draw(gs::vecs(gen_int())
                .min_size(i("minimum") as usize).max_size(i("maximum") as usize))]),
            "counted" => {
                let n = tc.draw(gen_int());
                let hi = if p["sized"] == true { i("hi") / n.max(1) } else { i("hi") };
                let draws = event["draws"].as_array_mut().unwrap();
                draws.push(json!(n));
                for _ in 0..n {
                    draws.push(json!(tc.draw(ints(i("lo"), hi))));
                }
                event["draws"].take()
            }
            "dependent" => {
                let a = tc.draw(gen_int());
                let b = tc.draw(gen_int());
                json!([a, b, tc.draw(ints(a.min(b), a.max(b)))])
            }
            _ => unreachable!(),
        };
        event["draws"] = draws;
        if p["kind"] == "tree" || p["kind"] == "tree-mapped" {
            event["verdict"] = json!("pass");
            return;
        }
        let first = &event["draws"][0];
        let value = if let Some(list) = first.as_array() {
            list.iter().map(|v| v.as_i64().unwrap()).sum::<i64>()
        } else if let Some(n) = first.as_i64() {
            n
        } else {
            event["verdict"] = json!("pass");
            return;
        };
        if (p["even_only"] == true && value % 2 != 0)
            || p["multiple_of"].as_i64().is_some_and(|m| value % m != 0) {
            event["verdict"] = json!("reject");
            tc.assume(false);
        }
        if p["fail_at"].as_i64().is_some_and(|n| n <= value)
            && value <= p["fail_through"].as_i64().unwrap_or(value) {
            event["verdict"] = json!("fail");
            panic!("baseline counterexample");
        }
        event["verdict"] = json!("pass");
    }).settings(settings);
    let runner = match request["blob"].as_str() {
        Some(blob) => runner.reproduce_failure(blob),
        None => runner,
    };
    let status = match catch_unwind(AssertUnwindSafe(|| runner.run())) {
        Ok(()) => "pass",
        Err(e) => {
            let msg = e.downcast_ref::<String>().map(String::as_str)
                .or_else(|| e.downcast_ref::<&str>().copied()).unwrap_or("unknown panic");
            if msg == "baseline counterexample" { "fail" }
            else if msg.contains("FailedHealthCheck: FilterTooMuch") { "health_check" }
            else if msg.contains("Unsatisfiable") { "unsatisfiable" }
            else { return json!({"error":msg}); }
        }
    };
    json!({"trace":events, "status":status})
}

fn main() {
    std::panic::set_hook(Box::new(|_| {}));
    println!("{}", json!({"core":hegel::engine_version(),"binding":"0.54.8"}));
    for line in io::stdin().lock().lines() {
        println!("{}", check(serde_json::from_str(&line.unwrap()).unwrap()));
    }
}
