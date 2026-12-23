
use stream::Runner;

#[test]
fn projection_and_rejection() {
    for span in 0..=255u32 {
        for offset in (0..=256).chain([u32::MAX]) {
            assert_eq!(cap_offset(offset, span), offset.min(span));
            let replay = stream::replay_offset(-127, span as i32 - 127, offset);
            assert_eq!(replay, (offset <= span).then(|| offset as i32 - 127));
        }
    }
}

#[test]
fn ineligible_and_fixed_draws_do_not_advance() {
    for seed in [0, 1, 99, u64::MAX] {
        let mut a = Runner::new(seed, 1).next_case();
        let mut b = Runner::new(seed, 1).next_case();
        assert_eq!(a.integer(-128, 128), None);
        assert_eq!(a.integer(1, 0), None);
        assert_eq!(a.integer(-255, -255), Some(-255));
        assert_eq!(a.boolean(f64::NAN), None);
        assert_eq!(a.boolean(0.0), Some(false));
        assert_eq!(a.boolean(1.0), Some(true));
        for _ in 0..100 {
            assert_eq!(a.integer(-128, 127), b.integer(-128, 127));
            assert_eq!(a.boolean(0.125), b.boolean(0.125));
        }
    }
}

// Test transport only. Receives program parameters, never expected values.
fn main() {
    use std::io::{self, BufRead};
    for line in io::stdin().lock().lines() {
        let line = line.unwrap();
        let mut args = line.split_whitespace();
        let seed = args.next().unwrap().parse().unwrap();
        let count: usize = args.next().unwrap().parse().unwrap();
        let mut runner = Runner::new(seed, count);
        let kind = args.next().unwrap();
        let lo = args.next().unwrap().parse().unwrap();
        let hi = args.next().unwrap().parse().unwrap();
        for _ in 0..count {
            let mut case = runner.next_case();
            let draw = match kind {
                "boolean" => case.boolean(0.5).unwrap() as i32,
                "integer" => case.integer(lo, hi).unwrap(),
                _ => panic!("unsupported test kind"),
            };
            print!("{draw} ");
        }
        println!();
    }
}
