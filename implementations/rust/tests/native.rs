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
    for mode in 0..5 {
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
fn replay_uses_first_complete_stream() {
    let mut blob = vec![1];
    blob.extend(miniz_oxide::deflate::compress_to_vec_zlib(
        &[1, 0, 0, 0, 1, 0],
        6,
    ));
    blob.push(0);
    let err = catch_unwind(|| {
        Hegel::new(|tc| resume_unwind(Box::new(tc.draw(gs::booleans()))))
            .reproduce_failure(STANDARD.encode(blob))
            .run()
    })
    .unwrap_err();
    assert_eq!(err.downcast_ref::<bool>(), Some(&false));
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

#[test]
fn scalar_failure_schedule() {
    use hegel::Phase::*;
    let mut confirmations = 0;
    let mut attempts = Vec::new();
    let mut final_blob = String::new();
    let err = catch_unwind(std::panic::AssertUnwindSafe(|| {
        Hegel::new(|tc| {
            let x = tc.draw(gs::integers::<i64>().min_value(-20).max_value(20));
            match tc.phase() {
                Generate => (),
                Unreported => {
                    assert_eq!(x, 2);
                    confirmations += 1;
                }
                Shrink => attempts.push((x, tc.eligible() && x >= 1)),
                Final => final_blob = tc.failure_blob(),
            }
            if x >= 1 {
                resume_unwind(Box::new(x))
            }
        })
        .settings(Settings::new().seed(Some(1)).test_cases(32))
        .run()
    }))
    .unwrap_err();
    assert_eq!(err.downcast_ref::<i64>(), Some(&1));
    assert_eq!(confirmations, 5);
    assert_eq!(
        attempts,
        [
            (0, false),
            (1, true),
            (-1, false),
            (-20, false),
            (-2, false),
            (3, false),
            (-3, false)
        ]
    );
    assert_eq!(final_blob, "AAEAAAAACgEAAAAB");
}

#[test]
fn shrinking_cannot_invent_a_failure_by_running_out_of_choices() {
    let err = catch_unwind(|| {
        Hegel::new(|tc| {
            let n = tc.draw(gs::integers::<u8>().max_value(10));
            if n == 0 {
                tc.draw(gs::booleans());
                return;
            }
            resume_unwind(Box::new(n))
        })
        .settings(Settings::new().seed(Some(2)).test_cases(32))
        .run()
    })
    .unwrap_err();
    assert_eq!(err.downcast_ref::<u8>(), Some(&1));
}

#[test]
fn filter_limits() {
    for (suppress, limit, reason) in [(false, 50, "filter_too_much"), (true, 459, "unsatisfiable")]
    {
        let mut count = 0;
        let err = catch_unwind(std::panic::AssertUnwindSafe(|| {
            Hegel::new(|tc| {
                count += 1;
                tc.draw(gs::integers::<i8>());
                tc.assume(false);
            })
            .settings(Settings::new().suppress_filter(suppress))
            .run()
        }))
        .unwrap_err();
        assert_eq!(count, limit);
        assert_eq!(err.downcast_ref::<&str>(), Some(&reason));
    }
}

#[test]
fn fixed_pair_mutation_and_replay() {
    let pair = gs::vecs(gs::integers::<u8>().max_value(1))
        .min_size(2)
        .max_size(2);
    let mut generated = Vec::new();
    let mut blob = String::new();
    let err = catch_unwind(std::panic::AssertUnwindSafe(|| {
        Hegel::new(|tc| {
            let xs = tc.draw(&pair);
            if tc.phase() == hegel::Phase::Generate {
                generated.push(xs.clone());
            }
            if xs.iter().sum::<u8>() >= 2 {
                blob = tc.failure_blob();
                resume_unwind(Box::new(xs))
            }
        })
        .settings(
            Settings::new()
                .seed(Some(5877597224025531635))
                .test_cases(11),
        )
        .run()
    }))
    .unwrap_err();
    assert_eq!(generated.len(), 11);
    assert_eq!(&generated[9..], &[vec![1, 0], vec![1, 1]]);
    assert_eq!(err.downcast_ref::<Vec<u8>>(), Some(&vec![1, 1]));
    let err = catch_unwind(|| {
        Hegel::new(|tc| resume_unwind(Box::new(tc.draw(&pair))))
            .reproduce_failure(blob)
            .run()
    })
    .unwrap_err();
    assert_eq!(err.downcast_ref::<Vec<u8>>(), Some(&vec![1, 1]));
}

#[test]
fn pair_sum_minima() {
    for seed in 0..32 {
        let threshold = 1 + seed % 11;
        let err = catch_unwind(|| {
            Hegel::new(|tc| {
                let pair = tc.draw(
                    gs::vecs(gs::integers::<u64>().max_value(11))
                        .min_size(2)
                        .max_size(2),
                );
                if pair.iter().sum::<u64>() >= threshold {
                    resume_unwind(Box::new(pair))
                }
            })
            .settings(Settings::new().test_cases(64).seed(Some(seed)))
            .run()
        })
        .unwrap_err();
        assert_eq!(err.downcast_ref::<Vec<u64>>(), Some(&vec![0, threshold]));
    }
}

#[test]
fn replay_failure_before_end_of_tape() {
    for consumed in 0..=2 {
        let err = catch_unwind(|| {
            Hegel::new(|tc| {
                let xs = tc.draw(
                    gs::vecs(gs::integers::<u8>().max_value(31))
                        .min_size(consumed)
                        .max_size(consumed),
                );
                resume_unwind(Box::new(xs))
            })
            .reproduce_failure("AXicY2IAAi5GICEPpQACHABX")
            .run()
        })
        .unwrap_err();
        assert_eq!(err.downcast_ref::<Vec<u8>>(), Some(&vec![31; consumed]));
    }
}

#[test]
fn duplicate_mutations_advance_the_stream() {
    let mut sizes = vec![];
    Hegel::new(|tc| {
        let xs = tc.draw(
            gs::vecs(gs::integers::<u8>().max_value(0))
                .min_size(2)
                .max_size(5),
        );
        sizes.push(xs.len());
        assert_eq!(tc.choices().len(), 2 * xs.len() + 1);
    })
    .settings(Settings::new().test_cases(12).seed(Some(7)))
    .run();
    assert_eq!(sizes, [2, 3, 2, 5, 5, 5, 2, 5, 5, 4, 4, 3]);
}

#[test]
fn vector_minima_replay() {
    for seed in 0..32 {
        let threshold = 1 + seed % 9;
        let property = |tc: TestCase| {
            let xs = tc.draw(gs::vecs(gs::integers::<u64>().max_value(9)).max_size(6));
            if xs.iter().sum::<u64>() >= threshold {
                resume_unwind(Box::new((xs, tc.failure_blob())))
            }
        };
        let failure = catch_unwind(|| {
            Hegel::new(property)
                .settings(Settings::new().test_cases(64).seed(Some(seed)))
                .run()
        })
        .unwrap_err();
        let witness = failure.downcast_ref::<(Vec<u64>, String)>().unwrap();
        assert_eq!(witness.0, [threshold]);
        let replay =
            catch_unwind(|| Hegel::new(property).reproduce_failure(&witness.1).run()).unwrap_err();
        assert_eq!(replay.downcast_ref(), Some(witness));
        let wrong = catch_unwind(|| {
            Hegel::new(|tc| {
                let xs = tc.draw(
                    gs::vecs(gs::integers::<u64>().max_value(9))
                        .min_size(2)
                        .max_size(6),
                );
                resume_unwind(Box::new(xs))
            })
            .reproduce_failure(&witness.1)
            .run()
        })
        .unwrap_err();
        assert!(wrong.downcast_ref::<Vec<u64>>().is_none());
    }
}

#[test]
fn coordinated_vector_minima() {
    for (seed, budget, hi, max, threshold, minimum) in [
        (4840416558516898675, 1, 7, 2, 8, vec![1, 7]),
        (16876471439365264537, 1, 127, 2, 128, vec![1, 127]),
        (0, 64, 3, 4, 10, vec![1, 3, 3, 3]),
    ] {
        let property = |tc: TestCase| {
            let xs = tc.draw(gs::vecs(gs::integers::<u64>().max_value(hi)).max_size(max));
            if xs.iter().sum::<u64>() >= threshold {
                resume_unwind(Box::new((xs, tc.failure_blob())))
            }
        };
        let err = catch_unwind(|| {
            Hegel::new(property)
                .settings(Settings::new().test_cases(budget).seed(Some(seed)))
                .run()
        })
        .unwrap_err();
        let witness = err.downcast_ref::<(Vec<u64>, String)>().unwrap();
        assert_eq!(witness.0, minimum);
        let replay =
            catch_unwind(|| Hegel::new(property).reproduce_failure(&witness.1).run()).unwrap_err();
        assert_eq!(replay.downcast_ref(), Some(witness));
    }
}

#[test]
fn required_continuations_survive_shrinking() {
    let mut history = Vec::new();
    let err = catch_unwind(std::panic::AssertUnwindSafe(|| {
        Hegel::new(|tc| {
            let xs = tc.draw(
                gs::vecs(gs::integers::<u64>().max_value(5))
                    .min_size(2)
                    .max_size(4),
            );
            assert!(xs.len() >= 2);
            history.push(xs.clone());
            if xs.iter().sum::<u64>() >= 5 {
                resume_unwind(Box::new(xs));
            }
        })
        .settings(Settings::new().test_cases(1).seed(Some(728035019723207003)))
        .run()
    }))
    .unwrap_err();
    assert_eq!(err.downcast_ref::<Vec<u64>>(), Some(&vec![0, 5]));
    assert!(history.contains(&vec![1, 0]));
}

#[hegel::test]
fn arbitrary_width_bounds(tc: TestCase) {
    use hegel::IBig;
    let bits = tc.draw(gs::integers::<u16>().min_value(63).max_value(2048));
    let edge = IBig::ONE << usize::from(bits);
    let x = tc.draw(gs::big_integers(-&edge, edge.clone()));
    assert!(x >= -&edge && x <= edge);
    let singleton = gs::big_integers(x.clone(), x.clone());
    assert_eq!(tc.draw(&singleton), x);
}

#[test]
fn arbitrary_width_shrink_and_replay() {
    use hegel::IBig;
    for bits in [63usize, 127, 128, 255, 511, 1024] {
        for negative in [false, true] {
            let edge = IBig::ONE << bits;
            let at = |d: i32| {
                let n = &edge + IBig::from(d);
                if negative { -n - IBig::ONE } else { n }
            };
            let target = at(2);
            let (lo, hi) = if negative {
                (at(3), at(1))
            } else {
                (at(1), at(3))
            };
            let g = gs::big_integers(lo, hi);
            let body = |tc: TestCase| {
                let x = tc.draw(&g);
                if (negative && x <= target) || (!negative && x >= target) {
                    resume_unwind(Box::new((x, tc.failure_blob())));
                }
            };
            let failure = |blob: Option<&str>| {
                let runner =
                    Hegel::new(body).settings(Settings::new().seed(Some(1)).test_cases(64));
                let runner = if let Some(encoded) = blob {
                    runner.reproduce_failure(encoded)
                } else {
                    runner
                };
                let err = catch_unwind(|| runner.run()).unwrap_err();
                *err.downcast::<(IBig, String)>().unwrap()
            };
            let original = failure(None);
            assert_eq!(original.0, target);
            assert_eq!(failure(Some(&original.1)), original);
            if bits == 511 && !negative {
                assert_eq!(original.1, "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==");
            }
            let stale = catch_unwind(|| {
                Hegel::new(|tc| {
                    let _ = tc.draw(&g);
                })
                .reproduce_failure(&original.1)
                .run()
            });
            assert!(stale.is_err());
        }
    }
}

#[test]
fn dependent_bounds() {
    fn triple(tc: TestCase) -> [i128; 3] {
        let a = tc.integer(0, 1);
        let b = tc.integer(0, 1);
        let c = tc.integer(a.min(b), a.max(b));
        assert!((a.min(b)..=a.max(b)).contains(&c));
        [a, b, c]
    }
    let mut rows = Vec::new();
    Hegel::new(|tc| rows.push(triple(tc)))
        .settings(
            Settings::new()
                .seed(Some(15755400384264957320))
                .test_cases(11),
        )
        .run();
    assert_eq!(&rows[9..], &[[1, 0, 0], [1, 1, 1]]);

    // Encoded choices [0,0,1] violate the derived singleton interval.
    let err = catch_unwind(|| {
        Hegel::new(|tc| {
            triple(tc);
            panic!("accepted stale value");
        })
        .reproduce_failure("AXicY2YAAi5GBnSKEQACDwAm")
        .run();
    })
    .unwrap_err();
    assert_eq!(err.downcast_ref::<&str>(), Some(&"incompatible integer"));
}
