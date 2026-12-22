use hegel::{Hegel, Settings, TestCase, generators as gs, generators::Generator};
use std::panic::{catch_unwind, resume_unwind};

#[hegel::test]
fn composition(tc: TestCase) {
    let a = tc.draw(gs::sampled_from(vec![0, 1, 2]));
    let range = gs::integers::<i32>().min_value(a).max_value(20);
    let x = tc.draw(range.flat_map(|n| gs::just(n).map(|k| k * 2)));
    assert!((2 * a..=40).contains(&x));
    assert_eq!(x % 2, 0);
    assert!(!tc.draw(gs::weighted_booleans(0.0)));
    assert!(tc.draw(gs::weighted_booleans(1.0)));
}

#[test]
fn vector_with_wide_elements() {
    let items = gs::integers::<u128>().min_value(u128::MAX - 133);
    let vector = gs::vecs(items).min_size(1).max_size(4);
    Hegel::new(|tc| {
        let xs = tc.draw(&vector);
        assert!((1..=4).contains(&xs.len()));
        assert!(xs.iter().all(|&v| v >= u128::MAX - 133));
    })
    .settings(Settings::new().seed(Some(782)).test_cases(8))
    .run();
}

#[test]
fn replay_and_changed_predicate() {
    fn run(blob: Option<&str>, threshold: i64) -> Box<dyn std::any::Any + Send> {
        catch_unwind(|| {
            let runner = Hegel::new(|tc| {
                let n = tc.draw(gs::integers::<i64>().min_value(0).max_value(255));
                tc.assume(n % 2 == 0);
                if n >= threshold {
                    resume_unwind(Box::new((n, tc.failure_blob())));
                }
            })
            .settings(Settings::new().seed(Some(7)).test_cases(128));
            if let Some(blob) = blob {
                runner.reproduce_failure(blob).run()
            } else {
                runner.run()
            }
        })
        .unwrap_err()
    }
    let initial = run(None, 17);
    let witness = initial.downcast_ref::<(i64, String)>().unwrap();
    assert_eq!(witness.0, 18);
    let replay = run(Some(&witness.1), 17);
    assert_eq!(replay.downcast_ref(), Some(witness));
    let fixed = run(Some(&witness.1), 19);
    assert_eq!(
        fixed.downcast_ref::<&str>(),
        Some(&"failure did not reproduce")
    );
}

#[test]
#[should_panic(expected = "Cannot have max_value < min_value")]
fn construction_defers_reversed_bound_check_until_draw() {
    let reversed = gs::integers::<i128>().min_value(1).max_value(-1);
    Hegel::new(|tc| {
        tc.draw(&reversed);
    })
    .run()
}

#[test]
fn signed_and_unsigned_endpoint_round_trip() {
    Hegel::new(|tc| {
        assert_eq!(
            tc.draw(gs::integers::<i128>().max_value(i128::MIN)),
            i128::MIN
        );
        assert_eq!(
            tc.draw(gs::integers::<u128>().min_value(u128::MAX)),
            u128::MAX
        );
        assert_eq!(tc.draw(gs::integers::<u64>().min_value(u64::MAX)), u64::MAX);
    })
    .settings(Settings::new().test_cases(1))
    .run()
}
