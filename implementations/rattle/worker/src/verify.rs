// Only verifier mode reads expected observations. Generation receives just
// program, seed and budget. Replay receives a program and decoded tape.
use super::{blob, generate, json, replay, Json};
use std::io::{self, Read};

pub(crate) fn same(x: &Json, y: &Json) -> bool {
    match (x, y) {
        (Json::Object(a), Json::Object(b)) => {
            a.len() == b.len()
                && a.iter().all(|(k, v)| match y.get(k) {
                    Some(w) => same(v, w),
                    None => false,
                })
        }
        (Json::Array(a), Json::Array(b)) => {
            a.len() == b.len() && a.iter().zip(b).all(|(v, w)| same(v, w))
        }
        (Json::Number(a), Json::Number(b)) => {
            let float = |s: &str| s.contains('.') || s.contains('e') || s.contains('E');
            if float(a) && float(b) {
                match (a.parse::<f64>(), b.parse::<f64>()) {
                    (Ok(v), Ok(w)) => v.is_finite() && v.to_bits() == w.to_bits(),
                    _ => false,
                }
            } else {
                a == b
            }
        }
        _ => x == y,
    }
}

fn verify(corpus: &Json) -> Option<(usize, usize, usize)> {
    let runs = corpus.get("runs")?.array()?;
    let mut matched = 0;
    let mut replayed = 0;
    let mut skipped = 0;
    for (index, run) in runs.iter().enumerate() {
        let p = run.get("program")?;
        let seed = run.get("seed")?.number()?.parse().ok()?;
        let budget = run
            .get("budget")
            .or_else(|| corpus.get("settings")?.get("test_cases"))?
            .number()?
            .parse()
            .ok()?;
        let result = run.get("result")?;
        let trace = run.get("trace")?;
        if let Some(text) = generate(p, seed, budget) {
            let actual = json::parse(&text)?;
            assert!(
                same(trace, actual.get("trace")?),
                "trace mismatch at run {index}"
            );
            assert!(
                same(result, actual.get("result")?),
                "result mismatch at run {index}"
            );
            matched += 1;
        } else {
            skipped += 1;
        }
        if let Some(encoded) = result.get("blob") {
            let bytes = encoded.text()?;
            let response = json::parse(&replay(p, blob::decode(bytes)?)?)?;
            assert!(
                same(trace.array()?.last()?, response.get("event")?),
                "replay mismatch at run {index}"
            );
            assert!(
                same(encoded, response.get("blob")?),
                "blob mismatch at run {index}"
            );
            replayed += 1;
        }
    }
    if runs.is_empty() {
        return None;
    }
    Some((matched, skipped, replayed))
}

pub fn stdin() {
    let mut input = String::new();
    io::stdin().lock().read_to_string(&mut input).unwrap();
    let (matched, skipped, replayed) = verify(&json::parse(&input).expect("invalid corpus JSON"))
        .expect("invalid corpus or failure replay");
    println!("matched={matched} skipped={skipped} replayed={replayed}");
}

#[test]
fn negative_controls() {
    for (a, b) in [
        (r#"{"was_forced":false}"#, r#"{"was_forced":true}"#),
        ("0.0", "-0.0"),
        ("1", "1.0"),
        ("true", "1"),
        ("9007199254740992", "9007199254740993"),
        ("[1,2]", "[2,1]"),
    ] {
        assert!(!same(&json::parse(a).unwrap(), &json::parse(b).unwrap()));
    }
    assert!(same(
        &json::parse(r#"{"b":0.5,"a":1}"#).unwrap(),
        &json::parse(r#"{"a":1,"b":5e-1}"#).unwrap()
    ));
}
