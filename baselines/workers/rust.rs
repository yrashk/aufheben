use hegel::{generators as gs, Database, Generator, HealthCheck, Hegel, Phase, Settings, Verbosity};
use serde_json::{Value, json};
use std::io::{self, BufRead};
use std::panic::{catch_unwind, AssertUnwindSafe};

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
        let draws = match p["kind"].as_str().unwrap() {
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
            "dependent" => {
                let a = tc.draw(gen_int());
                let b = tc.draw(gen_int());
                json!([a, b, tc.draw(ints(a.min(b), a.max(b)))])
            }
            _ => unreachable!(),
        };
        event["draws"] = draws;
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
