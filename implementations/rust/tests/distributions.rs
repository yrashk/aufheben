// Adapted from tests/numbers/test_distributions.rs at d5c3c738. See LICENSE.hegel.
use hegel::generators::{self as gs, Generator};
use hegel::{Hegel, Settings, TestCase};
use std::sync::{Arc, Mutex};

fn sample<T: Send + 'static>(
    n: u64,
    seed: u64,
    draw: impl Fn(&TestCase) -> T + Send + Sync + 'static,
) -> Vec<T> {
    let out = Arc::new(Mutex::new(Vec::new()));
    let sink = Arc::clone(&out);
    Hegel::new(move |tc| {
        let v = draw(&tc);
        sink.lock().unwrap().push(v);
    })
    .settings(Settings::new().test_cases(n).seed(Some(seed)))
    .run();
    let vs = Arc::try_unwrap(out).ok().unwrap().into_inner().unwrap();
    assert!(
        vs.len() as u64 >= n / 2,
        "only {} samples collected",
        vs.len()
    );
    vs
}

mod booleans {
    use super::*;

    fn true_rate(seed: u64, g: impl Generator<bool> + Send + Sync + 'static) -> f64 {
        let vs = sample(2_000, seed, move |tc| {
            let mut trues = 0u32;
            for _ in 0..64 {
                if tc.draw_silent(&g) {
                    trues += 1;
                }
            }
            trues
        });
        let total: u64 = vs.iter().map(|&t| u64::from(t)).sum();
        total as f64 / (vs.len() as u64 * 64) as f64
    }

    #[test]
    fn unweighted_booleans_are_roughly_fair() {
        let r = true_rate(0xB1, gs::booleans());
        assert!((0.4..=0.6).contains(&r), "true rate {r:.4}; expected ~0.5");
    }

    #[test]
    fn weighted_booleans_roughly_match_their_weight() {
        let r = true_rate(0xB2, gs::weighted_booleans(0.05));
        assert!((0.01..=0.15).contains(&r), "p=0.05 true rate {r:.4}");
        let r = true_rate(0xB3, gs::weighted_booleans(0.9));
        assert!((0.8..=0.97).contains(&r), "p=0.9 true rate {r:.4}");
        let r = true_rate(0xB4, gs::weighted_booleans(0.25));
        assert!((0.15..=0.35).contains(&r), "p=0.25 true rate {r:.4}");
    }
}
