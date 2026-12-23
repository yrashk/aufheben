use hegel::{Hegel, Settings, TestCase, generators as gs};
use std::panic::{catch_unwind, resume_unwind};

#[test]
fn distinct_attempts_and_replay() {
    let mut starts = 0;
    let mut complete = 0;
    let mut saved = None;
    fn values(tc: &TestCase) -> Vec<i128> {
        tc.unique(2, 5, || tc.integer(0, 3))
    }
    Hegel::new(|tc| {
        starts += 1;
        let xs = values(&tc);
        assert!((2..=4).contains(&xs.len()));
        for (i, x) in xs.iter().enumerate() {
            assert!(!xs[..i].contains(x))
        }
        if tc.choices().len() > 2 * xs.len() + 1 {
            saved = Some((tc.failure_blob(), xs))
        }
        complete += 1;
    })
    .settings(Settings::new().seed(Some(17)).test_cases(64))
    .run();
    assert!(starts > 64);
    assert_eq!(complete, 64);
    let (blob, xs) = saved.unwrap();
    let failure = catch_unwind(|| {
        Hegel::new(|tc| {
            let actual = values(&tc);
            resume_unwind(Box::new((tc.failure_blob(), actual)));
        })
        .reproduce_failure(&blob)
        .run()
    })
    .unwrap_err();
    assert_eq!(
        *failure.downcast::<(String, Vec<i128>)>().unwrap(),
        (blob, xs)
    );
}

#[test]
fn filtered_attempts_interrupt_before_property() {
    let mut count = 0;
    Hegel::new(|tc| {
        let n = tc.filtered(|| tc.integer(0, 5), |x| x % 2 != 0);
        assert_eq!(n % 2, 1);
        assert!((1..=3).contains(&tc.choices().len()));
        count += 1;
    })
    .settings(Settings::new().seed(Some(23)).test_cases(64))
    .run();
    assert_eq!(count, 64);
    for (suppress, expected) in [(false, "filter_too_much"), (true, "unsatisfiable")] {
        let e = catch_unwind(|| {
            Hegel::new(|tc| {
                tc.filtered(|| tc.integer(0, 0), |x| *x != 0);
            })
            .settings(Settings::new().seed(Some(1)).suppress_filter(suppress))
            .run()
        })
        .unwrap_err();
        assert_eq!(*e.downcast::<&str>().unwrap(), expected);
    }
}

#[test]
fn selection_removes_positions_and_interleaves_values() {
    Hegel::new(|tc| {
        let picks = tc.select_map(3, 3, 3, |i| (i, tc.draw(gs::booleans())));
        let mut positions: Vec<_> = picks.iter().map(|p| p.0).collect();
        positions.sort_unstable();
        assert_eq!(positions, [0, 1, 2]);
        assert_eq!(tc.choices().len(), 6);
    })
    .settings(Settings::new().seed(Some(101)).test_cases(32))
    .run();
}

#[test]
fn empty_spans_on_either_side_of_pair() {
    let mut pairs = vec![];
    Hegel::new(|tc| {
        tc.span("empty", || ());
        let pair = tc.span("pair", || {
            (tc.draw(gs::booleans()), tc.draw(gs::booleans()))
        });
        tc.span("empty", || ());
        pairs.push(pair);
    })
    .settings(
        Settings::new()
            .seed(Some(635340061526619149))
            .test_cases(11),
    )
    .run();
    assert_eq!(pairs[10], (false, false));
}

#[test]
fn recursive_limits_and_replay_after_leaf_overflow() {
    fn tree(tc: &TestCase, depth: usize, limit: usize) -> (usize, usize) {
        tc.binary_tree(
            depth,
            limit,
            || {
                let x = tc.integer(-3, 2);
                assert!((-3..=2).contains(&x));
                (1, 0)
            },
            |(n, a), (m, b)| (n + m, 1 + a.max(b)),
        )
    }
    let mut saved = None;
    for (depth, limit) in [(10, 1), (0, 65), (6, 32), (3, 9)] {
        Hegel::new(|tc| {
            let (leaves, height) = tree(&tc, depth, limit);
            assert!(leaves <= limit && height <= depth);
            if limit == 1 && tc.choices().len() > 3 {
                saved = Some(tc.failure_blob());
            }
        })
        .settings(Settings::new().seed(Some(3)).test_cases(64))
        .run();
    }
    let blob = saved.expect("no abandoned branch");
    let failure = catch_unwind(|| {
        Hegel::new(|tc| {
            let value = tree(&tc, 10, 1);
            resume_unwind(Box::new((tc.failure_blob(), value)));
        })
        .reproduce_failure(&blob)
        .run()
    })
    .unwrap_err();
    assert_eq!(
        *failure.downcast::<(String, (usize, usize))>().unwrap(),
        (blob.clone(), (1, 0))
    );
    let changed = catch_unwind(|| {
        Hegel::new(|tc| {
            assert_eq!(tree(&tc, 10, 1), (1, 0));
        })
        .reproduce_failure(&blob)
        .run()
    })
    .unwrap_err();
    assert_eq!(
        *changed.downcast::<&str>().unwrap(),
        "failure did not reproduce"
    );
}

#[test]
fn depth_zero_forces_a_terminal() {
    Hegel::new(|tc| {
        let n = tc.binary_tree(0, 1, || tc.integer(0, 5), |_, _| panic!("unexpected pair"));
        assert!((0..=5).contains(&n));
        assert!(matches!(
            tc.choices().as_slice(),
            [
                hegel::Choice::Boolean {
                    value: false,
                    forced: true,
                    p: 0.0
                },
                hegel::Choice::Integer { .. },
                hegel::Choice::Boolean {
                    value: false,
                    forced: false,
                    p: 0.5
                },
            ]
        ));
    })
    .settings(Settings::new().seed(Some(1)).test_cases(16))
    .run();
}

#[test]
fn repeated_required_list_cuts() {
    use hegel::{Choice, Phase};
    use std::panic::AssertUnwindSafe;

    // Both APIs borrow the same engine. Observe an interrupted draw before
    // unwinding, so three identical attempts must remain visible separately.
    for (hi, seed, threshold, count) in [
        (1, 1451880, 1, 27),
        (2, 1451875, 1, 58),
        (2, 1451875, 2, 63),
    ] {
        let generator = || {
            gs::vecs(gs::integers::<u64>().max_value(hi))
                .min_size(3)
                .max_size(4)
        };
        let mut history = Vec::new();
        let failure = catch_unwind(AssertUnwindSafe(|| {
            Hegel::new(|tc| {
                let draw = catch_unwind(AssertUnwindSafe(|| tc.draw(generator())));
                history.push((tc.phase(), tc.eligible(), tc.choices(), draw.is_err()));
                let xs = draw.unwrap_or_else(|e| resume_unwind(e));
                if xs.iter().sum::<u64>() >= threshold {
                    resume_unwind(Box::new((xs, tc.failure_blob())));
                }
            })
            .settings(Settings::new().seed(Some(seed)).test_cases(1))
            .run()
        }))
        .unwrap_err();
        let (minimum, blob) = *failure.downcast::<(Vec<u64>, String)>().unwrap();
        assert_eq!(minimum, [0, 0, threshold]);
        assert_eq!(history.len(), count);
        assert!(history[1..6].iter().all(|e| e.0 == Phase::Unreported));
        if hi == 2 {
            for (phase, eligible, nodes, interrupted) in &history[36..39] {
                assert!(*phase == Phase::Shrink && !eligible && *interrupted);
                assert!(matches!(
                    nodes.as_slice(),
                    [
                        Choice::Boolean {
                            value: true,
                            forced: true,
                            ..
                        },
                        Choice::Integer { value: 0, .. },
                        Choice::Boolean {
                            value: true,
                            forced: true,
                            ..
                        },
                        Choice::Integer { value: 2, .. },
                        Choice::Boolean {
                            value: true,
                            forced: true,
                            ..
                        }
                    ]
                ));
            }
        }
        let replay = catch_unwind(|| {
            Hegel::new(|tc| {
                let xs = tc.draw(generator());
                if xs.iter().sum::<u64>() >= threshold {
                    resume_unwind(Box::new((xs, tc.failure_blob())));
                }
            })
            .reproduce_failure(&blob)
            .run()
        })
        .unwrap_err();
        assert_eq!(
            *replay.downcast::<(Vec<u64>, String)>().unwrap(),
            (minimum, blob)
        );
    }
}

#[test]
fn forced_tree_stop_can_complete_a_short_replay() {
    // Three depth-zero leaves. The third stop is absent after two retries.
    let tape = "AAgAAAABAAAKAQAAAAEBAQEAAAoBAAAAAgEBAQAACgEAAAAD";
    let failure = catch_unwind(|| {
        Hegel::new(|tc| {
            let leaf = tc.binary_tree(0, 1, || tc.integer(1, 3), |_, _| unreachable!());
            let choices = tc.choices();
            assert_eq!(choices.len(), 9);
            assert!(matches!(
                choices.last(),
                Some(hegel::Choice::Boolean {
                    p: 0.5,
                    value: false,
                    forced: true
                })
            ));
            resume_unwind(Box::new(leaf));
        })
        .reproduce_failure(tape)
        .run()
    })
    .unwrap_err();
    assert_eq!(*failure.downcast::<i128>().unwrap(), 3);
}
