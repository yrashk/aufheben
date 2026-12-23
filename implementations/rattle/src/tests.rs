use crate::stream::Runner;
use crate::{cap_offset, stream};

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

#[test]
fn absolute_replay_and_minimum() {
    let edges = [i32::MIN, -256, -1, 0, 1, 255, i32::MAX];
    for lo in edges {
        for hi in edges {
            for value in edges {
                let expected = if lo <= value && value <= hi {
                    Some(value)
                } else {
                    None
                };
                assert_eq!(crate::replay_integer(lo, hi, value), expected);
            }
            if lo <= hi {
                assert_eq!(crate::simplest(lo, hi), 0.max(lo).min(hi));
            }
        }
    }
}

#[test]
fn every_flag_byte_and_constraint() {
    for i in 0..=255u8 {
        let decoded = crate::read_flag(i);
        assert_eq!(
            decoded.map(crate::flag_byte),
            if i < 2 { Some(i) } else { None }
        );
    }
    for forced in [false, true] {
        for required in [false, true] {
            for x in [false, true] {
                assert_eq!(
                    crate::replay_flag(forced, required, x),
                    if !forced || required == x {
                        Some(x)
                    } else {
                        None
                    }
                );
            }
        }
    }
}

#[test]
fn shrink_order_matches_interleaving() {
    let mut previous = 0;
    for index in 0..=510 {
        let rank = crate::checked_rank((index + 1) / 2, index % 2 == 1).unwrap();
        assert_eq!(rank, index);
        assert!(!crate::improves(rank, previous, true));
        assert!(!crate::improves(previous, rank, false));
        assert_eq!(crate::improves(previous, rank, true), index > 0);
        previous = rank;
    }
    assert_eq!(crate::checked_rank(256, true), None);
}

#[test]
fn translated_interval_against_widened_arithmetic() {
    let points = [0, 1, 2, 254, 255, 256, u32::MAX - 1, u32::MAX];
    for a in points {
        for b in points {
            for x in points {
                let sum = u64::from(a) + u64::from(x);
                assert_eq!(
                    crate::decode_offset(a, b, x),
                    if sum <= u64::from(b) {
                        Some(sum as u32)
                    } else {
                        None
                    }
                );
                assert_eq!(
                    crate::round_trip(a, b, x),
                    if a <= x && x <= b { Some(x) } else { None }
                );
                if a <= b {
                    assert_eq!(crate::sample_interval(a, b, x).unwrap(), sum.min(u64::from(b)) as u32);
                }
            }
        }
    }
}
