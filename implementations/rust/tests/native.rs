use base64::{Engine, engine::general_purpose::STANDARD};
use hegel::{Hegel, Settings, TestCase, generators as gs, generators::Generator};
use std::panic::{catch_unwind, resume_unwind};

#[hegel::test]
fn composed(tc: TestCase) {
    let lo = tc.draw(gs::integers::<i16>());
    let hi = tc.draw(gs::integers::<i16>().min_value(lo));
    let n = tc.draw(
        gs::integers::<i16>()
            .min_value(lo)
            .max_value(hi)
            .map(i32::from),
    );
    assert!((i32::from(lo)..=i32::from(hi)).contains(&n));
}

#[test]
fn replay_actual_failure() {
    let mut blob = String::new();
    let mut values = vec![];
    let mut body = |tc: TestCase| {
        let n = tc.draw(gs::integers::<u64>().min_value(1 << 63));
        let flag = tc.draw(gs::booleans());
        values.push((n, flag));
        blob = tc.failure_blob();
        resume_unwind(Box::new(42usize));
    };
    let err = catch_unwind(std::panic::AssertUnwindSafe(|| {
        Hegel::new(&mut body)
            .settings(Settings::new().seed(Some(37)).test_cases(1))
            .run()
    }))
    .unwrap_err();
    assert_eq!(err.downcast_ref::<usize>(), Some(&42));
    let original = blob.clone();
    let err = catch_unwind(std::panic::AssertUnwindSafe(|| {
        Hegel::new(|tc| {
            values.push((tc.draw(gs::integers::<u64>()), tc.draw(gs::booleans())));
            assert_eq!(tc.failure_blob(), original);
            resume_unwind(Box::new(42usize));
        })
        .reproduce_failure(&original)
        .run()
    }))
    .unwrap_err();
    assert_eq!(err.downcast_ref::<usize>(), Some(&42));
    assert_eq!(values[0], values[1]);
}

#[test]
fn reject_incompatible() {
    let blob = STANDARD.encode([0, 1, 0, 0, 0, 1, 1]);
    for mode in 0..6 {
        let result = catch_unwind(|| {
            Hegel::new(|tc| {
                match mode {
                    0 => {
                        tc.draw(gs::integers::<u64>());
                    }
                    1 => {
                        tc.draw(gs::weighted_booleans(0.));
                    }
                    2 => {
                        tc.draw(gs::booleans());
                        tc.draw(gs::booleans());
                    }
                    3 => {
                        tc.draw(gs::booleans());
                        return;
                    }
                    4 => {
                        tc.draw(gs::booleans());
                        tc.assume(false);
                    }
                    _ => {}
                }
                resume_unwind(Box::new(42usize));
            })
            .reproduce_failure(&blob)
            .run()
        });
        assert!(result.unwrap_err().downcast_ref::<usize>().is_none());
    }
}

#[test]
fn rejects_trailing_zlib_data() {
    let mut blob = vec![1];
    blob.extend(miniz_oxide::deflate::compress_to_vec_zlib(
        &[1, 0, 0, 0, 1, 0],
        6,
    ));
    blob.push(0);
    let err = catch_unwind(|| {
        Hegel::new(|_| resume_unwind(Box::new(42usize)))
            .reproduce_failure(STANDARD.encode(blob))
            .run()
    })
    .unwrap_err();
    assert!(err.downcast_ref::<usize>().is_none());
}

#[test]
fn inverse_cdf_rounding() {
    // Reduced integer-tails witness, F57. A platform exp_m1 can differ by one ULP.
    let mut trace = Vec::new();
    Hegel::new(|tc| {
        trace.push(
            tc.draw(
                gs::integers::<i64>()
                    .min_value(-(1 << 61))
                    .max_value(-(1 << 51)),
            ),
        );
    })
    .settings(
        Settings::new()
            .seed(Some(11941615908667851908))
            .test_cases(31),
    )
    .run();
    assert_eq!(trace[29], -427015873581530304);
}
