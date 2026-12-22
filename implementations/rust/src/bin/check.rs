//! Standalone verifier and newline-delimited JSON adapter.
use dashu_int::IBig;
use hegel::{Choice, Hegel, Phase, Settings, TestCase, generators as gs};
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
    panic!("invalid integer {x}")
}
fn encode(n: i128) -> J {
    if n <= i64::MIN as i128 || n > i64::MAX as i128 {
        json!(["integer", n.to_string()])
    } else {
        json!(n as i64)
    }
}
fn big(x: &J) -> IBig {
    let n = if let Some(v) = x.as_i64() {
        IBig::from(v)
    } else {
        x[1].as_str().unwrap().parse().unwrap()
    };
    assert_eq!(encode_big(&n), *x);
    n
}
fn encode_big(n: &IBig) -> J {
    match i128::try_from(n) {
        Ok(v) => encode(v),
        Err(_) => json!(["integer", n.to_string()]),
    }
}
fn node(n: Choice) -> J {
    match n {
        Choice::Boolean { p, value, forced } => {
            json!({"type":"boolean","value":value,"was_forced":forced,"constraints":{"p":p}})
        }
        Choice::BigInteger { lo, hi, value } => {
            json!({"type":"integer","value":encode_big(&value),"was_forced":false,"constraints":{"min_value":encode_big(&lo),"max_value":encode_big(&hi),"weights":null,"shrink_towards":0}})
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
        "integer" if tc.phase() == Phase::Final => {
            encode_big(&tc.replay_integer(big(&p["lo"]), big(&p["hi"])))
        }
        "integer" if p["lo"].is_array() || p["hi"].is_array() => {
            let (lo, hi) = (big(&p["lo"]), big(&p["hi"]));
            if let (Ok(a), Ok(b)) = (i128::try_from(&lo), i128::try_from(&hi)) {
                if a >= i64::MIN as i128
                    && b <= u64::MAX as i128
                    && a.abs_diff(b) <= u64::MAX as u128
                {
                    return encode(tc.integer(a, b));
                }
            }
            encode_big(&tc.draw(gs::big_integers(lo, hi)))
        }
        "integer" | "affine" => {
            let mut x = tc.integer(int(&p["lo"]), int(&p["hi"]));
            if p["kind"] == "affine" {
                x = x * int(&p["scale"]) + int(&p["offset"])
            }
            encode(x)
        }
        "list" => {
            struct Range(i128, i128);
            impl gs::Generator<i128> for Range {
                fn do_draw(&self, tc: &TestCase) -> i128 {
                    tc.integer(self.0, self.1)
                }
            }
            let max = p["maximum"].as_u64().unwrap();
            assert!(max <= 1024);
            let elements = Range(int(&p["lo"]), int(&p["hi"]));
            let generator = gs::vecs(elements)
                .min_size(p["minimum"].as_u64().unwrap() as usize)
                .max_size(max as usize);
            J::Array(tc.draw(generator).into_iter().map(encode).collect())
        }
        "dependent" => {
            let (lo, hi) = (int(&p["lo"]), int(&p["hi"]));
            let a = tc.integer(lo, hi);
            let b = tc.integer(lo, hi);
            let c = tc.integer(a.min(b), a.max(b));
            J::Array(vec![encode(a), encode(b), encode(c)])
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
        let value = match catch_unwind(AssertUnwindSafe(|| scalar(&tc, p))) {
            Ok(v) => v,
            Err(e) => {
                if tc.phase() == Phase::Shrink {
                    let nodes = tc.choices().into_iter().map(node).collect::<Vec<_>>();
                    trace.push(json!({"draws":[],"choice_nodes":nodes,"phase":"shrink","verdict":"interrupted","accepted":false}));
                }
                resume_unwind(e)
            }
        };
        let rejected = (p["even_only"] == true && big(&value) % IBig::from(2) != IBig::ZERO)
            || (!p["multiple_of"].is_null() && big(&value) % big(&p["multiple_of"]) != IBig::ZERO);
        let fail = if p["fail_at"].is_null() {
            replay
        } else {
            let n = if p["kind"] == "list" {
                value.as_array().unwrap().iter().map(big).sum::<IBig>()
            } else {
                big(&value)
            };
            n >= big(&p["fail_at"]) && (p["fail_through"].is_null() || n <= big(&p["fail_through"]))
        };
        let nodes = tc.choices().into_iter().map(node).collect::<Vec<_>>();
        let phase = match tc.phase() {
            Phase::Generate => "generate",
            Phase::Unreported => "unreported",
            Phase::Shrink => "shrink",
            Phase::Final => "final",
        };
        let draws = if p["kind"] == "dependent" {
            value
        } else {
            json!([value])
        };
        let mut event = json!({"draws":draws,"choice_nodes":nodes,"phase":phase,"verdict":if rejected{"reject"}else if fail{"fail"}else{"pass"}});
        if phase == "unreported" {
            event["choice_nodes"] = J::Null;
        }
        if phase == "shrink" {
            event["accepted"] = json!(tc.eligible() && fail && !rejected);
        }
        trace.push(event);
        tc.assume(!rejected);
        if fail {
            resume_unwind(Box::new(Failure(json!(tc.failure_blob()))));
        }
    };
    let seed = if replay {
        0
    } else {
        req["seed"]
            .as_u64()
            .unwrap_or_else(|| int(&req["seed"]).try_into().unwrap())
    };
    let budget = req["budget"].as_u64().unwrap_or(32);
    let runner = Hegel::new(body).settings(
        Settings::new()
            .test_cases(budget)
            .seed(Some(seed))
            .suppress_filter(p["suppress_filter"] == true),
    );
    let outcome = catch_unwind(AssertUnwindSafe(|| {
        if replay {
            runner
                .reproduce_failure(req["blob"].as_str().unwrap())
                .run()
        } else {
            runner.run()
        }
    }));
    let result = match outcome {
        Ok(()) => json!({"status":"pass"}),
        Err(e) => match e.downcast::<Failure>() {
            Ok(f) => {
                let event = trace.last().unwrap();
                if replay {
                    return json!({"event":event,"blob":f.0});
                }
                assert_eq!(event["phase"], "final", "unsupported shrink");
                json!({"status":"fail","draws":event["draws"],"blob":f.0})
            }
            Err(e) => match e.downcast_ref::<&str>().copied() {
                Some("filter_too_much") => {
                    json!({"status":"health_check","check":"filter_too_much"})
                }
                Some("unsatisfiable") => json!({"status":"unsatisfiable"}),
                _ => resume_unwind(e),
            },
        },
    };
    json!({"trace":trace,"result":result})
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
            let simple = p["kind"] == "list"
                || matches!(
                    p["kind"].as_str(),
                    Some("integer" | "affine" | "boolean" | "weighted" | "dependent")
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
            }
            if simple {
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
    let hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        if !matches!(
            info.payload().downcast_ref::<&str>(),
            Some(&"filter_too_much") | Some(&"unsatisfiable")
        ) {
            hook(info)
        }
    }));
    if let Some(dir) = std::env::args().nth(1) {
        let mut c = Counts::default();
        verify(Path::new(&dir), &mut c);
        assert!(c.runs > 0 && c.replays > 0);
        println!(
            "{} complete runs, {} calls, {} additional replays, {} skipped",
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
