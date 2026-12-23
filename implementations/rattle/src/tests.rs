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
        assert_eq!(a.integer(i32::MAX, i32::MIN), None);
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
                    assert_eq!(
                        crate::sample_interval(a, b, x).unwrap(),
                        sum.min(u64::from(b)) as u32
                    );
                }
            }
        }
    }
}

#[test]
fn multiply_high_matches_wide_product() {
    let words = [0, 1, 2, 255, 65535, 1 << 31, u32::MAX - 1, u32::MAX];
    for count in words {
        for first in words {
            for second in words {
                let input = ((first as u128) << 32) + second as u128;
                let expected = ((input * count as u128) >> 64) as u32;
                assert_eq!(crate::lazy_index(first, second, count), expected);
                assert_eq!(crate::bounded_index(first, second, count), expected);
                if !crate::needs_word(first, count) {
                    assert_eq!(crate::bounded_index(first, 0, count), expected);
                }
            }
        }
    }
}

#[test]
fn every_signed_byte_round_trips() {
    for byte in 0..=255u8 {
        assert_eq!(crate::byte_round_trip(byte), Some(byte));
        assert_eq!(crate::decode_i8(byte), (byte as i8) as i32);
        assert_eq!(crate::flag_round_trip(byte != 0), Some(byte != 0));
        assert_eq!(
            crate::replay_bit(byte, true, true),
            if byte == 1 { Some(true) } else { None }
        );
    }
}

#[test]
fn binary_minimum_agrees_with_enumeration() {
    for lo in 0..10 {
        for hi in 0..10 {
            for threshold in 0..12 {
                let expected = (lo..=hi).find(|&x| x >= threshold);
                assert_eq!(crate::threshold_minimum(lo, hi, threshold), expected);
            }
        }
    }
    assert_eq!(
        crate::threshold_minimum(0, u32::MAX, u32::MAX),
        Some(u32::MAX)
    );
}

#[test]
fn signed_mixture_boundaries() {
    let mut runner = Runner::new(32902, 512);
    for _ in 0..512 {
        let mut case = runner.next_case();
        for (lo, hi) in [
            (i32::MIN, i32::MAX),
            (i32::MIN, i32::MIN + 1),
            (i32::MAX - 1, i32::MAX),
            (-128, 128),
            (65535, 65537),
            (-510511, -510509),
            (-32768, 32767),
        ] {
            let x = case.integer(lo, hi).unwrap();
            assert!(lo <= x && x <= hi);
            assert_eq!(crate::replay_integer(lo, hi, x), Some(x));
        }
    }
}

#[test]
fn wide_order_matches_small_model_and_extremes() {
    for m in 0..=255 {
        for positive in [true, false] {
            assert_eq!(
                crate::wide_rank(m, positive),
                crate::checked_rank(m, positive).unwrap() as u64
            );
        }
    }
    assert_eq!(crate::wide_rank(u32::MAX, false), 8589934590);
    assert_eq!(crate::wide_rank(1 << 31, true), 4294967295);
    assert!(crate::wide_improves(4294967295, 4294967296, true));
    assert!(!crate::wide_improves(4294967295, 4294967296, false));
}

#[test]
fn signed_record_boundaries_and_closed_windows() {
    for width in 1..8 {
        let edge = 1i64 << (8 * width - 1);
        for x in [-edge - 1, -edge, -edge + 1, edge - 1, edge, edge + 1] {
            let mut shifted = x;
            let mut count = 1;
            while shifted < -128 || shifted > 127 {
                shifted >>= 8;
                count += 1;
            }
            assert_eq!(crate::signed_width64(x), count);
            assert_eq!(crate::fails_window(-edge, edge, x), x >= -edge && x <= edge);
            assert!(!crate::fails_window(edge, -edge, x));
            assert!(crate::fails_window(x, x, x));
        }
    }
    for x in [i64::MIN, i64::MAX] {
        assert_eq!(crate::signed_width64(x), 8);
        assert!(crate::fails_window(i64::MIN, i64::MAX, x));
    }
}

#[test]
fn full_span_translation_rejects_the_first_excess_offset() {
    for lo in [i64::MIN, -1, 0, 1, i64::MAX] {
        for hi in [i64::MIN, -1, 0, 1, i64::MAX] {
            let size = crate::cardinality64(lo, hi);
            assert_eq!(crate::translate64(lo, hi, size), None);
            assert_eq!(crate::translate64(lo, hi, u128::MAX), None);
            if lo <= hi {
                assert_eq!(crate::translate64(lo, hi, 0), Some(lo));
                assert_eq!(crate::translate64(lo, hi, size - 1), Some(hi));
            } else {
                assert_eq!(size, 0);
            }
        }
    }
}

#[test]
fn signed_sampler_endpoint_and_carry_cases() {
    for lo in [i128::MIN, -1, 0, 1, i128::MAX] {
        assert_eq!(crate::signed_round_trip(lo), lo);
        for hi in [i128::MIN, -1, 0, 1, i128::MAX] {
            if lo > hi {
                assert_eq!(crate::sample128(lo, hi, 0, 0), None);
                continue;
            }
            let span = hi.abs_diff(lo);
            assert_eq!(crate::span128(lo, hi), Some(span));
            assert_eq!(crate::sample128(lo, hi, 0, 0), Some(lo));
            assert_eq!(crate::sample128(lo, hi, u128::MAX, u128::MAX), Some(hi));
            if span < u128::MAX {
                assert_eq!(crate::translate128(lo, hi, span + 1), None);
            }
        }
    }
    let third = u128::MAX / 3;
    assert_eq!(crate::sample128(-1, 1, third, 0), Some(-1));
    assert_eq!(crate::sample128(-1, 1, third, u128::MAX), Some(0));
}

#[test]
fn negative_draws() {
    // The callback sees only negative values, including the upper bound of minus one.
    let failure = stream::check_integer(0, 32, -100, -1, |x| x <= -1).unwrap();
    assert_eq!(failure, None);
}

#[test]
fn legal_positions() {
    // A false verdict lets the runner try smaller inputs with the same callback.
    let failure = stream::check_integer(0, 32, 0, 9, |x| {
        cap_offset(x as u32, 9) == x as u32
    }).unwrap();
    assert_eq!(failure, None);
}

#[test]
fn callback_reduces_both_sides_and_checks_the_witness() {
    assert_eq!(stream::check_integer(0, 1, -100, -1, |x| x > -7), Ok(Some((-22, -7))));
    let (first, best) = stream::check_integer(123, 60, -100, 100, |x| x < 17)
        .unwrap().unwrap();
    assert_eq!((first, best), (100, 17));
    assert_eq!(crate::replay_integer(-100, 100, best), Some(17));
    assert!(stream::check_integer(0, 0, -1, 1, |_| true).is_err());
    assert!(stream::check_integer(0, 1, 1, -1, |_| true).is_err());
    let mut count = 0;
    assert!(stream::check_integer(0, 2, 0, 0, |_| {
        count += 1;
        count > 1
    }).is_err());
}
