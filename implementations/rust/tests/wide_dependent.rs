use hegel::{Choice, Hegel, IBig, Settings, generators as gs};

#[test]
fn copy_rebuilds_the_wide_interval() {
    for bits in [129usize, 258, 1024] {
        let base = IBig::ONE << bits;
        let endpoints = gs::big_integers(base.clone(), &base + IBig::from(32));
        let mut rows = Vec::new();
        Hegel::new(|tc| {
            let a = tc.draw(&endpoints);
            let b = tc.draw(&endpoints);
            let (lo, hi) = if a <= b { (&a, &b) } else { (&b, &a) };
            let x = tc.dependent_big_integer(lo.clone(), hi.clone());
            assert!(lo <= &x && &x <= hi);
            let nodes = tc.choices();
            assert!(matches!(
                &nodes[2],
                Choice::BigInteger { lo: l, hi: h, value } if l == lo && h == hi && value == &x
            ));
            rows.push([a, b, x].map(|n| u32::try_from(n - &base).unwrap()));
        })
        .settings(Settings::new().seed(Some(42)).test_cases(12))
        .run();
        assert_eq!(&rows[9..], &[[17, 20, 17], [20, 20, 20], [17, 17, 17]]);
    }
}

#[test]
#[should_panic(expected = "incompatible integer")]
fn explicit_replay_rejects_a_stale_wide_choice() {
    let low = IBig::ONE << 258usize;
    let high = &low + IBig::ONE;
    let mut blob = String::new();
    Hegel::new(|tc| {
        tc.big_integer(high.clone(), high.clone());
        blob = tc.failure_blob();
    })
    .settings(Settings::new().seed(Some(42)).test_cases(1))
    .run();
    Hegel::new(|tc| {
        tc.dependent_big_integer(low.clone(), low.clone());
    })
    .reproduce_failure(&blob)
    .run();
}
