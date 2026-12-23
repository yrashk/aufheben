use hegel::{Hegel, Settings, generators as gs};
use std::panic::{catch_unwind, resume_unwind};

#[test]
fn nested_clone_shrinks_and_replays_under_both_frontends() {
    fn run(blob: Option<&str>, threshold: i64) -> Box<dyn std::any::Any + Send> {
        catch_unwind(|| {
            let runner = Hegel::new(|tc| {
                let leaf = tc.clone().clone();
                let n = leaf.draw(gs::integers::<i64>().min_value(0).max_value(255));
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
    assert_eq!(witness.0, 17);
    assert_eq!(run(Some(&witness.1), 17).downcast_ref(), Some(witness));
    let fixed = run(Some(&witness.1), 18);
    assert_eq!(
        fixed.downcast_ref::<&str>(),
        Some(&"failure did not reproduce")
    );
}
