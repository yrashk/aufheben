//! Standalone verifier and newline-delimited JSON adapter.
use base64::{Engine, engine::general_purpose::STANDARD};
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
fn compact_bounds(lo: &IBig, hi: &IBig) -> Option<(i128, i128)> {
    let (a, b) = (i128::try_from(lo).ok()?, i128::try_from(hi).ok()?);
    (a >= i64::MIN as i128 && b <= u64::MAX as i128 && a.abs_diff(b) <= u64::MAX as u128)
        .then_some((a, b))
}
fn encode_big(n: &IBig) -> J {
    match i128::try_from(n) {
        Ok(v) => encode(v),
        Err(_) => json!(["integer", n.to_string()]),
    }
}
fn wire(x: f64) -> J {
    if !x.is_finite() || x.to_bits() == (-0.0f64).to_bits() {
        json!(["float", encode(x.to_bits() as i128)])
    } else {
        json!(x)
    }
}
fn node(n: Choice) -> J {
    match n {
        Choice::Clone { value, spans } => {
            json!({"type":"clone","value":value.into_iter().map(node).collect::<Vec<_>>(),"constraints":{"spans":spans},"was_forced":false})
        }
        Choice::Float {
            lo,
            hi,
            snm,
            allow_nan,
            allow_infinity,
            value,
        } => {
            json!({"type":"float","value":wire(value),"was_forced":false,
        "constraints":{"min_value":wire(lo),"max_value":wire(hi),"allow_nan":allow_nan,
        "allow_infinity":allow_infinity,"smallest_nonzero_magnitude":snm}})
        }
        Choice::Bytes { lo, hi, value } => {
            json!({"type":"bytes","value":["bytes",STANDARD.encode(value)],"was_forced":false,"constraints":{"min_size":lo,"max_size":hi}})
        }
        Choice::Text {
            lo,
            hi,
            value,
            ranges,
        } => {
            json!({"type":"string","value":value,"was_forced":false,"constraints":{"min_size":lo,"max_size":hi,"intervals":ranges}})
        }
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

fn shape(p: &J) -> String {
    let kind = p["kind"].as_str().unwrap();
    match kind {
        "tuple" | "branch" => format!(
            "{}({})",
            kind,
            p["parts"]
                .as_array()
                .unwrap()
                .iter()
                .map(shape)
                .collect::<Vec<_>>()
                .join(",")
        ),
        "sequence" => format!("sequence({})", shape(&p["element"])),
        "weighted" => "boolean".into(),
        _ => kind.into(),
    }
}

fn sizes(p: &J) -> (usize, usize) {
    let lo = p["minimum"].as_u64().unwrap();
    let hi = p["maximum"].as_u64().unwrap();
    assert!(lo <= hi && hi <= 1024, "unsupported size");
    (lo as usize, hi as usize)
}

fn supported(p: &J) -> bool {
    match p["kind"].as_str() {
        Some("streams") => true,
        Some("tuple" | "branch") => p["parts"]
            .as_array()
            .is_some_and(|xs| xs.iter().all(supported)),
        Some("sequence") => p["fail_at"].is_null() && supported(&p["element"]),
        Some(
            "integer" | "boolean" | "weighted" | "list" | "dependent" | "affine" | "constant"
            | "sample" | "filter" | "unique" | "set" | "flatmap" | "subsequence" | "permutation"
            | "dict" | "tree" | "ipv4" | "ipv6" | "uuid" | "float" | "binary" | "text"
            | "characters",
        ) => true,
        _ => false,
    }
}

fn draw(tc: &TestCase, p: &J) -> J {
    tc.span(&shape(p), || draw_inner(tc, p))
}
fn draw_inner(tc: &TestCase, p: &J) -> J {
    match p["kind"].as_str().unwrap() {
        "float" => {
            let bound = |k: &str, d| p.get(k).map_or(d, |x| x.as_f64().unwrap());
            let x = tc.float_interval(
                u32::try_from(int(&p["width"])).unwrap(),
                bound("lo", f64::NEG_INFINITY),
                bound("hi", f64::INFINITY),
                p["lo_open"] == true,
                p["hi_open"] == true,
            );
            json!(["f64", format!("{:016x}", x.to_bits())])
        }
        "binary" | "text" => {
            let lo = usize::try_from(int(&p["minimum"])).unwrap();
            let hi = usize::try_from(int(&p["maximum"])).unwrap();
            if p["kind"] == "binary" {
                json!(["bytes", STANDARD.encode(tc.binary(lo, hi))])
            } else {
                json!(tc.text(lo, hi, p["alphabet"].as_str()))
            }
        }
        "characters" => json!(tc.character(
            u32::try_from(int(&p["min_codepoint"])).unwrap(),
            u32::try_from(int(&p["max_codepoint"])).unwrap(),
            p["codec"].as_str().unwrap(),
            p["include_characters"].as_str().unwrap(),
            p["exclude_characters"].as_str().unwrap()
        )),
        "ipv4" => {
            let address = if p["base"].is_null() {
                tc.ipv4()
            } else {
                let base = u32::try_from(int(&p["base"])).unwrap();
                tc.ipv4_in(base.into(), u8::try_from(int(&p["prefix"])).unwrap())
            };
            json!(address.to_string())
        }
        "ipv6" => {
            if p["mixed"] == true && tc.integer(0, 1) == 0 {
                json!(tc.ipv4().to_string())
            } else {
                json!(format!("{:032x}", u128::from(tc.ipv6())))
            }
        }
        "uuid" => {
            let version = u8::try_from(int(&p["version"])).unwrap();
            let bytes = tc.uuid_bytes((version != 0).then_some(version), p["allow_nil"] == true);
            json!(format!("{:032x}", u128::from_be_bytes(bytes)))
        }
        "tree" => {
            let depth = p["depth"].as_u64().unwrap() as usize;
            let leaves = p["leaves"].as_u64().unwrap() as usize;
            assert!(leaves <= 4096);
            let (lo, hi) = (int(&p["lo"]), int(&p["hi"]));
            tc.binary_tree(
                depth,
                leaves,
                || tc.span("integer", || encode(tc.integer(lo, hi))),
                |a, b| J::Array(vec![a, b]),
            )
        }
        "constant" => p["value"].clone(),
        "sample" | "branch" => {
            let sample = p["kind"] == "sample";
            let parts = p[if sample { "values" } else { "parts" }]
                .as_array()
                .unwrap();
            let x = &parts[tc.integer(0, parts.len() as i128 - 1) as usize];
            if sample { x.clone() } else { draw(tc, x) }
        }
        "sequence" => {
            struct Element<'a>(&'a J);
            impl gs::Generator<J> for Element<'_> {
                fn do_draw(&self, tc: &TestCase) -> J {
                    draw(tc, self.0)
                }
            }
            let (lo, hi) = sizes(p);
            J::Array(tc.draw(gs::vecs(Element(&p["element"])).min_size(lo).max_size(hi)))
        }
        "set" | "unique" | "flatmap" | "filter" => {
            let (lo, hi) = (int(&p["lo"]), int(&p["hi"]));
            let element = || tc.span("integer", || tc.integer(lo, hi));
            if p["kind"] == "filter" {
                let d = int(&p["divisor"]);
                assert!(d > 0);
                return encode(tc.filtered(element, |x| x % d != 0));
            }
            if p["kind"] == "flatmap" {
                assert!(0 <= lo && hi <= 1024);
                let n = element();
                let flags: Vec<_> = (0..n).map(|_| tc.draw(gs::booleans())).collect();
                return json!([n, flags]);
            }
            let (min, max) = sizes(p);
            assert!(min as i128 <= hi - lo + 1);
            let mut xs = tc.unique(min, max, element);
            if p["kind"] == "set" {
                xs.sort_unstable();
                json!(["set", xs.into_iter().map(encode).collect::<Vec<_>>()])
            } else {
                J::Array(xs.into_iter().map(encode).collect())
            }
        }
        "permutation" | "subsequence" | "dict" => {
            let xs = p["values"].as_array().unwrap();
            let n = xs.len();
            let (lo, hi) = if p["kind"] == "permutation" {
                (n, n)
            } else {
                sizes(p)
            };
            if p["kind"] == "dict" {
                let keys = xs
                    .iter()
                    .map(|x| x.as_str().unwrap())
                    .collect::<std::collections::HashSet<_>>();
                assert_eq!(keys.len(), n, "duplicate keys");
                let pairs = tc.select_map(n, lo, hi, |i| {
                    (
                        xs[i].as_str().unwrap().to_owned(),
                        J::Bool(tc.draw(gs::booleans())),
                    )
                });
                return J::Object(pairs.into_iter().collect());
            }
            let mut indices = tc.select_map(n, lo, hi, |i| i);
            if p["kind"] == "subsequence" {
                indices.sort_unstable()
            }
            J::Array(indices.into_iter().map(|i| xs[i].clone()).collect())
        }
        "boolean" => json!(tc.draw(gs::booleans())),
        "weighted" => json!(tc.draw(gs::weighted_booleans(p["p"].as_f64().unwrap()))),
        "integer" if tc.phase() == Phase::Final => {
            encode_big(&tc.replay_integer(big(&p["lo"]), big(&p["hi"])))
        }
        "integer" if p["lo"].is_array() || p["hi"].is_array() => {
            let (lo, hi) = (big(&p["lo"]), big(&p["hi"]));
            if let Some((a, b)) = compact_bounds(&lo, &hi) {
                return encode(tc.integer(a, b));
            }
            encode_big(&tc.draw(gs::big_integers(lo, hi)))
        }
        "integer" | "affine" => {
            let sample = || tc.integer(int(&p["lo"]), int(&p["hi"]));
            let mut x = if p["kind"] == "affine" {
                tc.span("integer", sample)
            } else {
                sample()
            };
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
            let (lo, hi) = (big(&p["lo"]), big(&p["hi"]));
            if let Some((lo, hi)) = compact_bounds(&lo, &hi) {
                let a = tc.integer(lo, hi);
                let b = tc.integer(lo, hi);
                let c = tc.dependent_integer(a.min(b), a.max(b));
                return J::Array(vec![encode(a), encode(b), encode(c)]);
            }
            // Keep all three choices in the same representation even when
            // the derived interval fits in a smaller machine word.
            let a = tc.draw(gs::big_integers(lo.clone(), hi.clone()));
            let b = tc.draw(gs::big_integers(lo, hi));
            let (left, right) = if a <= b { (&a, &b) } else { (&b, &a) };
            let c = tc.dependent_big_integer(left.clone(), right.clone());
            J::Array(vec![encode_big(&a), encode_big(&b), encode_big(&c)])
        }
        "tuple" => J::Array(
            p["parts"]
                .as_array()
                .unwrap()
                .iter()
                .map(|part| draw(tc, part))
                .collect(),
        ),
        _ => panic!("unsupported generator"),
    }
}

// Carry the consumed prefix out of a completed callback. On list or integer replay
// this includes successful callbacks after a threshold change.
struct Completed(J);
fn run(req: &J) -> J {
    let p = &req["program"];
    let total = p["kind"] == "counted-sum";
    let counted = p["kind"] == "counted" || total;
    let streams = p["kind"] == "streams";
    let replay = match req.get("op").and_then(J::as_str).unwrap_or("run") {
        "run" => false,
        "replay" => true,
        _ => panic!("unsupported operation"),
    };
    if total && !replay {
        assert!(
            ((p["shrink"] == false
                && matches!(p["hi"].as_u64(), Some(1..=10))
                && matches!(req["budget"].as_u64(), Some(1..=24)))
                || (p["shrink"] == true && p["fail_at"] == 1
                    && matches!(p["hi"].as_u64(), Some(1..=10))
                    && (p["multiple_of"].is_null() || p["multiple_of"] == 1)
                    && p["even_only"] != true)
                || (p["shrink"] == true && p["fail_at"] == 0
                    && (req["budget"] != 1 || matches!(p["hi"].as_u64(), Some(0..=10)))))
                && !p["fail_at"].is_null()
                && big(&p["fail_at"]) >= IBig::ZERO
                && (p["fail_through"].is_null() || big(&p["fail_through"]) >= big(&p["fail_at"]))
                && (p["multiple_of"].is_null() || big(&p["multiple_of"]) > IBig::ZERO),
            "unsupported counted total generation"
        );
    }
    let count_max = if counted {
        let hi = p["hi"].as_u64().and_then(|n| usize::try_from(n).ok());
        assert!(
            p["lo"] == 0 && hi.is_some_and(|n| replay || n <= 65),
            "invalid count bounds"
        );
        hi
    } else {
        assert!(supported(p), "unsupported generator");
        None
    };
    let inspect = replay
        && (streams
            || counted
            || p["kind"] == "list"
            || p["kind"] == "integer"
            || p["kind"] == "affine");
    assert!(
        !inspect || !p["fail_at"].is_null(),
        "missing replay predicate"
    );
    let mut trace = vec![];
    let body = |tc: TestCase| {
        let mut draws = vec![];
        let value = match catch_unwind(AssertUnwindSafe(|| {
            if streams {
                let mut children = Vec::<TestCase>::new();
                for step in p["steps"].as_array().unwrap() {
                    let i = step[1].as_u64().unwrap() as usize;
                    let owner = if i == 0 { &tc } else { &children[i - 1] };
                    match step[0].as_str().unwrap() {
                        "clone" => children.push(owner.clone()),
                        "boolean" => draws.push(json!(owner.draw(gs::booleans()))),
                        "int" => {
                            let (lo, hi) = if step[2].is_null() {
                                (&p["lo"], &p["hi"])
                            } else {
                                (&step[2], &step[3])
                            };
                            // Match regular integer draws: the generator and its
                            // primitive each form a span. Both participate in
                            // selecting what to copy when the root also draws flags.
                            let x = owner
                                .span("integer", || owner.draw(gs::big_integers(big(lo), big(hi))));
                            draws.push(encode_big(&x));
                        }
                        _ => panic!("unknown operation"),
                    }
                }
                J::Array(std::mem::take(&mut draws))
            } else if let Some(maximum) = count_max {
                let xs = tc.draw_counted(maximum, p["sized"] == true);
                let mut out = vec![json!(xs.len())];
                out.extend(xs.into_iter().map(encode));
                J::Array(out)
            } else {
                draw(&tc, p)
            }
        })) {
            Ok(v) => v,
            Err(e) => {
                if tc.phase() == Phase::Generate && tc.interrupted(&*e) {
                    let nodes = tc.choices().into_iter().map(node).collect::<Vec<_>>();
                    trace.push(json!({"draws":[],"choice_nodes":nodes,"phase":"generate","verdict":"interrupted"}));
                }
                if tc.phase() == Phase::Shrink {
                    let nodes = tc.choices().into_iter().map(node).collect::<Vec<_>>();
                    let draws = if streams {
                        draws
                    } else if counted {
                        nodes.iter().map(|n| n["value"].clone()).collect::<Vec<_>>()
                    } else {
                        vec![]
                    };
                    trace.push(json!({"draws":draws,"choice_nodes":nodes,"phase":"shrink","verdict":"interrupted","accepted":false}));
                }
                resume_unwind(e)
            }
        };
        let numeric = || {
            if streams {
                value
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|v| match v.as_bool() {
                        Some(b) => IBig::from(u8::from(b)),
                        None => big(v),
                    })
                    .sum::<IBig>()
            } else if total {
                value.as_array().unwrap()[1..].iter().map(big).sum::<IBig>()
            } else if counted {
                big(&value[0])
            } else if p["kind"] == "list" {
                value.as_array().unwrap().iter().map(big).sum::<IBig>()
            } else {
                big(&value)
            }
        };
        let rejected = (p["even_only"] == true && numeric() % IBig::from(2) != IBig::ZERO)
            || (!p["multiple_of"].is_null() && numeric() % big(&p["multiple_of"]) != IBig::ZERO);
        let fail = if p["fail_at"].is_null() {
            replay
        } else {
            let n = numeric();
            n >= big(&p["fail_at"]) && (p["fail_through"].is_null() || n <= big(&p["fail_through"]))
        };
        let nodes = tc.choices().into_iter().map(node).collect::<Vec<_>>();
        let phase = match tc.phase() {
            Phase::Generate => "generate",
            Phase::Unreported => "unreported",
            Phase::Shrink => "shrink",
            Phase::Final => "final",
        };
        let draws = if streams || counted || p["kind"] == "dependent" {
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
        if fail || inspect {
            resume_unwind(Box::new(Completed(json!(tc.failure_blob()))));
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
            .shrink_clones(!streams || p["shrink"] == true)
            .shrink_counted(!total || p["shrink"] == true)
            .unit_total(total && p["fail_at"] == 1)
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
        Err(e) => match e.downcast::<Completed>() {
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
            let simple = supported(p);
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

#[test]
fn list_deletion_reorders_passes_and_replay_preserves_choices() {
    let mut program = json!({
        "kind":"list", "lo":0, "hi":3, "minimum":3, "maximum":5, "fail_at":9
    });
    let actual = run(&json!({"program":program,"seed":1451900,"budget":3}));
    let trace = actual["trace"].as_array().unwrap();
    assert_eq!(trace.len(), 198);
    assert_eq!(trace[130]["accepted"], true);
    let probes = trace[131..137]
        .iter()
        .map(|e| &e["draws"][0])
        .collect::<Vec<_>>();
    assert_eq!(
        json!(probes),
        json!([
            [3, 0, 3],
            [3, 1, 3],
            [3, 3, 0],
            [3, 3, 1],
            [3, 3, 2],
            [1, 1, 1]
        ])
    );
    let blob = &actual["result"]["blob"];
    let replay = |p: &J| run(&json!({"program":p,"op":"replay","blob":blob}));
    let mut expected = trace.last().unwrap().clone();
    assert_eq!(replay(&program)["event"], expected);
    program["fail_at"] = json!(10);
    expected["verdict"] = json!("pass");
    assert_eq!(replay(&program), json!({"event":expected,"blob":blob}));
    // Ordinary library callers still receive a reproduction error for
    // this passing property, even though the worker exposes the event.
    let public = catch_unwind(|| {
        Hegel::new(|tc| {
            let xs = tc.draw(
                gs::vecs(gs::integers::<u64>().max_value(3))
                    .min_size(3)
                    .max_size(5),
            );
            assert!(xs.iter().sum::<u64>() < 10);
        })
        .reproduce_failure(blob.as_str().unwrap())
        .run();
    })
    .unwrap_err();
    assert_eq!(
        public.downcast_ref::<&str>(),
        Some(&"failure did not reproduce")
    );

    // Rejected, malformed and absent predicates must not look like a pass.
    program["even_only"] = json!(true);
    assert!(catch_unwind(|| replay(&program)).is_err());
    program["even_only"] = json!(false);
    program["hi"] = json!(2);
    assert!(catch_unwind(|| replay(&program)).is_err());
    program["hi"] = json!(3);
    program.as_object_mut().unwrap().remove("fail_at");
    assert!(catch_unwind(|| replay(&program)).is_err());
}

#[test]
fn replay_integer_inspects_both_thresholds_only_for_valid_draws() {
    let mut p = json!({"kind":"integer","lo":0,"hi":20,"fail_at":10});
    let blob = "AAEAAAAACgEAAAAK";
    let replay = |p: &J| run(&json!({"program":p,"op":"replay","blob":blob}));
    let mut expected = replay(&p);
    assert_eq!(expected["event"]["verdict"], "fail");
    assert_eq!(expected["event"]["draws"], json!([10]));
    expected["event"]["verdict"] = json!("pass");
    p["fail_at"] = json!(11);
    assert_eq!(replay(&p), expected);
    p["fail_at"] = json!(0);
    p["fail_through"] = json!(9);
    assert_eq!(replay(&p), expected);
    p["multiple_of"] = json!(3);
    assert!(catch_unwind(|| replay(&p)).is_err());
    p["multiple_of"] = J::Null;
    p["hi"] = json!(9);
    assert!(catch_unwind(|| replay(&p)).is_err());
    p["hi"] = json!(20);
    p["fail_at"] = J::Null;
    assert!(catch_unwind(|| replay(&p)).is_err());
}

#[test]
fn counted_history_and_replay() {
    let p = json!({"kind":"counted","lo":0,"hi":11,"fail_at":0});
    let out = run(&json!({"program":p,"seed":16,"budget":1}));
    let calls = out["trace"].as_array().unwrap();
    assert_eq!(calls.len(), 74);
    let accepted: Vec<_> = calls
        .iter()
        .filter(|e| e["accepted"] == true)
        .map(|e| e["draws"][0].as_u64().unwrap())
        .collect();
    assert_eq!(accepted, [11, 11, 11, 0]);
    let mut req = json!({"op":"replay","program":p,"blob":out["result"]["blob"]});
    assert_eq!(run(&req)["event"], *calls.last().unwrap());
    req["program"]["fail_at"] = json!(1);
    assert_eq!(run(&req)["event"]["verdict"], "pass");
    req["program"] = json!({"kind":"affine","lo":0,"hi":0,"scale":2,"offset":1});
    assert!(catch_unwind(|| run(&req)).is_err());
}

#[test]
fn counted_replay_uses_the_recorded_length() {
    let mut p = json!({"kind":"counted","lo":0,"hi":66,"sized":true,"fail_at":0});
    let replay = |p: &J, blob: &str| run(&json!({"op":"replay","program":p,"blob":blob}));
    assert_eq!(
        replay(&p, "AAEAAAAACgEAAAAA")["event"]["draws"],
        json!([0])
    );
    assert!(catch_unwind(|| run(&json!({"program":p,"seed":0,"budget":1}))).is_err());

    // A two-element suffix consumes 1 and 33 but leaves 55 unread.
    let record = "AXicY2EAAi5GIMEEoRghlCKEMgcABOwAjA==";
    let mut result = replay(&p, record);
    assert_eq!(result["event"]["draws"], json!([2, 1, 33]));
    assert_eq!(result["blob"], "AXicY2YAAi5GIMEEoRghlCIAAlUASQ==");
    assert_eq!(result["event"]["choice_nodes"][2]["constraints"]["max_value"], 33);
    result["event"]["verdict"] = json!("pass");
    p["fail_at"] = json!(3);
    assert_eq!(replay(&p, record), result);
    p["hi"] = json!(65);
    assert!(catch_unwind(|| replay(&p, record)).is_err());
    p["hi"] = json!(i32::MAX);
    assert_eq!(replay(&p, record)["event"]["draws"], json!([2, 1, 33]));
    // A lone i32::MAX count must fail before requesting space for its suffix.
    assert!(catch_unwind(|| replay(&p, "AAEAAAAACgQAAAD///9/")).is_err());
}

#[test]
fn counted_callback_finds_filtered_minimum() {
    let mut tape = None;
    let mut body = |tc: TestCase| {
        let xs = tc.draw_counted(6, true);
        tc.assume(xs.len() % 3 == 0);
        if !xs.is_empty() {
            tape = Some((tc.failure_blob(), xs));
            resume_unwind(Box::new("multiple of three"));
        }
    };
    let failed = catch_unwind(AssertUnwindSafe(|| {
        Hegel::new(&mut body)
            .settings(Settings::new().seed(Some(55)).test_cases(32))
            .run()
    }));
    assert!(failed.is_err());
    let (blob, xs) = tape.unwrap();
    assert_eq!(xs, [0, 0, 0]);
    let mut reproduced = None;
    let _ = catch_unwind(AssertUnwindSafe(|| {
        Hegel::new(|tc: TestCase| {
            reproduced = Some(tc.draw_counted(6, true));
            resume_unwind(Box::new("multiple of three"));
        })
        .reproduce_failure(blob)
        .run()
    }));
    assert_eq!(reproduced, Some(xs));
}

#[test]
fn addresses_and_uuid_fields() {
    let mut calls = 0;
    Hegel::new(|tc: TestCase| {
        use std::net::Ipv4Addr;
        calls += 1;
        let all = Ipv4Addr::BROADCAST;
        assert_eq!(tc.ipv4_in(all, 32), all);
        let network = Ipv4Addr::new(128, 0, 0, 0);
        assert!(u32::from(tc.ipv4_in(network, 1)) >= 1 << 31);
        for version in 1..=5 {
            let bytes = tc.uuid_bytes(Some(version), false);
            assert_eq!(bytes[6] >> 4, version);
            assert_eq!(bytes[8] >> 6, 2);
        }
        assert_ne!(tc.uuid_bytes(None, false), [0; 16]);
        let _ = (tc.ipv4(), tc.ipv6());
    })
    .settings(Settings::new().seed(Some(431)).test_cases(128))
    .run();
    assert_eq!(calls, 128);
}

#[test]
fn byte_lengths_and_scalar_ranges() {
    Hegel::new(|tc: TestCase| {
        assert!((1..=256).contains(&tc.binary(1, 256).len()));
        let text = tc.text(3, 5, Some("🙂🙂"));
        assert!((3..=5).contains(&text.chars().count()));
        assert!(text.chars().all(|c| c == '🙂'));
        let c = tc.character(0xd7ff, 0xe000, "utf-8", "X", "");
        assert!(matches!(c, 'X' | '\u{d7ff}' | '\u{e000}'));
    })
    .settings(Settings::new().seed(Some(1452055)).test_cases(128))
    .run();
}

#[test]
fn float_replay_keeps_the_unrounded_choice() {
    let blob = "AAEAAAACNQXqTEdiT84=";
    let p = json!({"kind":"float","width":32});
    let result = run(&json!({"program":p,"op":"replay","blob":blob}));
    let event = &result["event"];
    assert_eq!(event["draws"], json!([["f64", "47ed891d20000000"]]));
    assert_eq!(
        event["choice_nodes"][0]["value"],
        json!(-1.6922165651346835e69)
    );
    assert_eq!(result["blob"], blob);
    let stale = catch_unwind(|| {
        Hegel::new(|tc| {
            let x = tc.float(32, f64::NEG_INFINITY, f64::INFINITY);
            assert!(x > 0.0);
        })
        .reproduce_failure(blob)
        .run();
    })
    .unwrap_err();
    assert_eq!(
        stale.downcast_ref::<&str>(),
        Some(&"failure did not reproduce")
    );
    let restricted = json!({"kind":"float","width":32,"lo":0.});
    assert!(
        catch_unwind(|| run(&json!({"program":restricted,"op":"replay","blob":blob}))).is_err()
    );
}

#[test]
fn float_tapes_preserve_zero_sign_and_nan_payload() {
    for bits in [0u64, 1 << 63, 0x7ff123456789abcd, 0xfff8000000000001] {
        let mut tape = vec![1, 0, 0, 0, 2];
        tape.extend(bits.to_le_bytes());
        let blob = STANDARD.encode([&[0][..], &tape].concat());
        let p = json!({"kind":"float","width":64});
        let result = run(&json!({"program":p,"op":"replay","blob":blob}));
        assert_eq!(
            result["event"]["draws"],
            json!([["f64", format!("{bits:016x}")]])
        );
        assert_eq!(
            result["event"]["choice_nodes"][0]["value"],
            wire(f64::from_bits(bits))
        );
    }
}

#[test]
fn cloned_stream_mutation_preserves_both_integer_spans() {
    // A reduced program with two parent draws of each type. Missing an
    // integer span shifts the selection of a copy group on callback 18.
    let result = run(&json!({
        "program":{"kind":"streams","lo":0,"hi":1,"steps":[
            ["clone",0],["int",0],["int",0],["boolean",0],["boolean",0],["int",1]
        ]},
        "seed":1363374988791113145_u64,"budget":31
    }));
    let event = &result["trace"][17];
    assert_eq!(event["draws"], json!([0, 0, true, false, 0]));
    assert_eq!(event["choice_nodes"][1]["value"], 0);
    assert_eq!(event["choice_nodes"][2]["value"], 0);
}

#[test]
fn boolean_copy_preserves_forced_endpoint() {
    let result = run(&json!({"seed":2, "budget":11, "program":{
        "kind":"tuple", "parts":[{"kind":"weighted","p":0.0},{"kind":"boolean"}]
    }}));
    assert_eq!(result["trace"][10]["draws"], json!([[false, true]]));
}

#[test]
fn exclusive_float_bounds_skip_both_signed_zeros() {
    for width in [32, 64] {
        let tiny = if width == 32 {
            f32::from_bits(1) as f64
        } else {
            f64::from_bits(1)
        };
        let result = run(&json!({"seed":1, "budget":2, "program":{
            "kind":"float","width":width,"lo":-0.0,"lo_open":true,"hi":2.0*tiny,"hi_open":true
        }}));
        for event in result["trace"].as_array().unwrap() {
            let node = &event["choice_nodes"][0];
            assert_eq!(node["constraints"]["min_value"], tiny);
            assert_eq!(node["constraints"]["max_value"], tiny);
            assert_eq!(node["value"], tiny);
        }
    }
}

#[test]
fn counted_sum_excludes_count_and_trailing_choice() {
    let mut request = json!({"op":"replay","program":{"kind":"counted-sum","lo":0,
        "hi":66,"sized":true,"multiple_of":17,"fail_at":34},
        "blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="});
    let event = &run(&request)["event"];
    assert_eq!(event["draws"], json!([2, 1, 33]));
    assert_eq!(event["verdict"], "fail");
    request["program"]["fail_at"] = json!(35);
    assert_eq!(run(&request)["event"]["verdict"], "pass");
}

#[test]
fn counted_sum_confirms_the_first_packet() {
    let mut request = json!({"seed":275,"budget":1,"program":{"kind":"counted-sum",
        "lo":0,"hi":10,"shrink":false,"fail_at":13}});
    let failure = run(&request);
    assert_eq!(failure["result"]["draws"], json!([3, 7, 3, 3]));
    assert_eq!(failure["trace"].as_array().unwrap().len(), 6);
    for i in 1..5 {
        assert_eq!(failure["trace"][i]["phase"], "unreported");
        assert_eq!(failure["trace"][i]["choice_nodes"], J::Null);
    }
    assert_eq!(failure["trace"][5]["phase"], "final");
    request["program"]["sized"] = json!(true);
    assert_eq!(run(&request)["result"]["status"], "pass");
}

#[test]
fn counted_sum_shrinks_to_empty() {
    let r = run(&json!({"seed":275,"budget":1,"program":{"kind":"counted-sum",
        "lo":0,"hi":10,"shrink":true,"fail_at":0}}));
    assert_eq!(r["trace"][0]["draws"], json!([3, 7, 3, 3]));
    assert_eq!(r["trace"][6]["draws"], json!([0]));
    assert_eq!(r["trace"][6]["accepted"], false);
    assert_eq!(r["result"]["blob"], "AAEAAAAACgEAAAAA");
}

#[test]
fn counted_sum_keeps_one_unit() {
    let r = run(&json!({"seed":38,"budget":1,"program":{"kind":"counted-sum",
        "lo":0,"hi":10,"shrink":true,"fail_at":1}}));
    assert_eq!(r["trace"][7]["accepted"], true);
    assert_eq!(r["trace"][8]["verdict"], "pass");
    assert_eq!(r["result"]["draws"], json!([1, 1]));
}

#[test]
fn counted_sum_lowers_first_reading() {
    let r = run(&json!({"seed":275,"budget":1,"program":{"kind":"counted-sum",
        "lo":0,"hi":10,"shrink":true,"fail_at":1}}));
    assert_eq!(r["trace"][9]["draws"], json!([7]));
    assert_eq!(r["trace"][10]["verdict"], "interrupted");
    assert_eq!(r["trace"][11]["accepted"], true);
    assert_eq!(r["result"]["draws"], json!([1, 1]));
}
