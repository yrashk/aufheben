//! Standalone verifier and newline-delimited JSON adapter.
use hegel::{Choice, Hegel, Settings, TestCase, generators as gs};
use serde_json::{Value as J, json};
use std::{
    fs,
    io::{self, BufRead},
    panic::{AssertUnwindSafe, catch_unwind, resume_unwind},
    path::Path,
};

fn int(x: &J) -> i128 {
    if let Some(n) = x.as_i64() {
        return i128::from(n);
    }
    if x[0] == "integer" {
        let n = x[1].as_str().unwrap().parse().unwrap();
        assert_eq!(encode(n), *x);
        return n;
    }
    panic!("invalid integer")
}
fn encode(n: i128) -> J {
    if n <= i64::MIN as i128 || n > i64::MAX as i128 {
        json!(["integer", n.to_string()])
    } else {
        json!(n as i64)
    }
}
fn node(n: Choice) -> J {
    match n {
        Choice::Boolean { p, value } => {
            json!({"type":"boolean","value":value,"was_forced":p==0.||p==1.,"constraints":{"p":p}})
        }
        Choice::Integer { lo, hi, value } => {
            json!({"type":"integer","value":encode(value),"was_forced":false,"constraints":{"min_value":encode(lo),"max_value":encode(hi),"weights":null,"shrink_towards":0}})
        }
    }
}

fn scalar(tc: &TestCase, p: &J) -> J {
    match p["kind"].as_str().unwrap() {
        "boolean" => json!(tc.draw(gs::booleans())),
        "weighted" => json!(tc.draw(gs::weighted_booleans(p["p"].as_f64().unwrap()))),
        "integer" | "affine" => {
            let mut x = tc.integer(int(&p["lo"]), int(&p["hi"]));
            if p["kind"] == "affine" {
                x = x * int(&p["scale"]) + int(&p["offset"])
            }
            encode(x)
        }
        "tuple" => J::Array(
            p["parts"]
                .as_array()
                .unwrap()
                .iter()
                .map(|part| scalar(tc, part))
                .collect(),
        ),
        _ => panic!("unsupported generator"),
    }
}

struct Failure(J);
fn run(req: &J) -> J {
    let p = &req["program"];
    let replay = match req.get("op").and_then(J::as_str).unwrap_or("run") {
        "run" => false,
        "replay" => true,
        _ => panic!("unsupported operation"),
    };
    let mut trace = vec![];
    let body = |tc: TestCase| {
        let value = scalar(&tc, p);
        let rejected = (p["even_only"] == true && int(&value) % 2 != 0)
            || (!p["multiple_of"].is_null() && int(&value) % int(&p["multiple_of"]) != 0);
        let fail = if p["fail_at"].is_null() {
            replay
        } else {
            let n = int(&value);
            n >= int(&p["fail_at"]) && (p["fail_through"].is_null() || n <= int(&p["fail_through"]))
        };
        let nodes = tc.choices().into_iter().map(node).collect::<Vec<_>>();
        let event = json!({"draws":[value],"choice_nodes":nodes,"phase":if replay{"final"}else{"generate"},"verdict":if rejected{"reject"}else if fail{"fail"}else{"pass"}});
        if rejected {
            trace.push(event);
            tc.assume(false)
        } else if fail {
            resume_unwind(Box::new(Failure(
                json!({"event":event,"blob":tc.failure_blob()}),
            )))
        } else {
            trace.push(event)
        }
    };
    if replay {
        let result = catch_unwind(AssertUnwindSafe(|| {
            Hegel::new(body)
                .reproduce_failure(req["blob"].as_str().unwrap())
                .run()
        }));
        match result.unwrap_err().downcast::<Failure>() {
            Ok(f) => return f.0,
            Err(e) => resume_unwind(e),
        }
    }
    assert!(
        p["fail_at"].is_null(),
        "threshold generation not implemented"
    );
    let seed = req["seed"]
        .as_u64()
        .unwrap_or_else(|| int(&req["seed"]).try_into().unwrap());
    let budget = req["budget"].as_u64().unwrap_or(32);
    Hegel::new(body)
        .settings(Settings::new().test_cases(budget).seed(Some(seed)))
        .run();
    json!({"trace":trace,"result":{"status":"pass"}})
}

#[derive(Default)]
struct Counts {
    runs: usize,
    calls: usize,
    replays: usize,
    skipped: usize,
}
fn verify(dir: &Path, counts: &mut Counts) {
    for entry in fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        if path.is_dir() {
            verify(&path, counts);
            continue;
        }
        if !path.extension().is_some_and(|ext| ext == "json") {
            continue;
        }
        let corpus: J = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        for item in corpus["runs"].as_array().expect("expected corpus") {
            let p = &item["program"];
            let simple = matches!(
                p["kind"].as_str(),
                Some("integer" | "affine" | "boolean" | "weighted")
            );
            if simple && item["result"]["status"] == "fail" {
                let blob = &item["result"]["blob"];
                let out = run(&json!({"op":"replay","program":p,"blob":blob}));
                assert_eq!(
                    out["event"],
                    *item["trace"].as_array().unwrap().last().unwrap(),
                    "{path:?} {p}"
                );
                assert_eq!(&out["blob"], blob);
                counts.replays += 1;
            } else if simple
                && p["fail_at"].is_null()
                && p["multiple_of"].is_null()
                && item["result"]["status"] == "pass"
            {
                let budget = item
                    .get("budget")
                    .unwrap_or(&corpus["settings"]["test_cases"]);
                let out = run(&json!({"program":p,"seed":item["seed"],"budget":budget}));
                assert_eq!(out["trace"], item["trace"], "{path:?} {p}");
                assert_eq!(out["result"], item["result"]);
                counts.runs += 1;
                counts.calls += item["trace"].as_array().unwrap().len();
            } else {
                counts.skipped += 1
            }
        }
    }
}
fn main() {
    if let Some(dir) = std::env::args().nth(1) {
        let mut c = Counts::default();
        verify(Path::new(&dir), &mut c);
        assert!(c.runs > 0 && c.replays > 0);
        println!(
            "{} generation runs, {} calls, {} replay-only runs, {} skipped",
            c.runs, c.calls, c.replays, c.skipped
        );
        return;
    }
    std::panic::set_hook(Box::new(|_| {}));
    for line in io::stdin().lock().lines().map_while(Result::ok) {
        let out = catch_unwind(|| run(&serde_json::from_str(&line).unwrap())).unwrap_or_else(|e| {
            let s = e
                .downcast_ref::<String>()
                .map(String::as_str)
                .or_else(|| e.downcast_ref::<&str>().copied())
                .unwrap_or("invalid request");
            json!({"error":s})
        });
        println!("{out}");
    }
}
