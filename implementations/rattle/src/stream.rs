// SplitMix64 and xoshiro256++ with Hegel's per-example initialization.
// See LICENSE.hegel. No I/O or dependencies on the reference engine.
#[cfg(test)]
use crate::cap_offset;

struct Words {
    s: [u64; 4],
}

fn mix(seed: u64) -> u64 {
    let first = (seed ^ (seed >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
    let second = (first ^ (first >> 27)).wrapping_mul(0x94d049bb133111eb);
    second ^ (second >> 31)
}

impl Words {
    fn pair(&mut self) -> u128 {
        let low = self.next() as u128;
        low | ((self.next() as u128) << 64)
    }

    fn uniform_words(&mut self, span: u128) -> (u128, u128) {
        let word = self.pair();
        if span == u128::MAX {
            return (word, 0);
        }
        let count = span + 1;
        let low = crate::scale_word(word, count).0;
        let extra = if crate::need_correction(low, count) {
            self.pair()
        } else {
            0
        };
        (word, extra)
    }

    fn next(&mut self) -> u64 {
        let [a, b, c, d] = self.s;
        let output = a.wrapping_add((a.wrapping_add(d)).rotate_left(23));
        self.s = [
            a ^ b ^ d,
            a ^ b ^ c,
            a ^ c ^ (b << 17),
            (b ^ d).rotate_left(45),
        ];
        output
    }

    fn fraction(&mut self) -> f64 {
        (self.next() >> 11) as f64 / 9007199254740992.0
    }

    fn gamma(&mut self, shape: f64) -> f64 {
        let raised = if shape < 1.0 { shape + 1.0 } else { shape };
        let d = raised - 1.0 / 3.0;
        let factor = 1.0 / (9.0 * d).sqrt();
        let sample = loop {
            let radius = (-2.0 * (1.0 - self.fraction()).ln()).sqrt();
            let normal = radius * (6.283185307179586 * self.fraction()).cos();
            let base = 1.0 + factor * normal;
            if base > 0.0 {
                let cube = base * base * base;
                let u = self.fraction();
                if u < 1.0 - 0.0331 * normal * normal * normal * normal
                    || u.ln() < 0.5 * normal * normal + d * (1.0 - cube + cube.ln())
                {
                    break d * cube;
                }
            }
        };
        if shape < 1.0 {
            sample * self.fraction().powf(1.0 / shape)
        } else {
            sample
        }
    }

    fn index(&mut self, count: u64) -> usize {
        let first = (self.next() >> 32) as u32;
        let second = if crate::needs_word(first, count as u32) {
            (self.next() >> 32) as u32
        } else {
            0
        };
        crate::bounded_index(first, second, count as u32) as usize
    }
}

pub struct Runner {
    root: Words,
    initial: bool,
}

pub struct Case {
    words: Words,
    weights: [f64; 4],
    pub float_weights: [f64; 17],
    pub minimal: bool,
}

impl Runner {
    pub fn new(seed: u64, budget: usize) -> Self {
        let mut s = [0u64; 4];
        let mut state = seed;
        for slot in &mut s {
            state = state.wrapping_add(0x9e3779b97f4a7c15);
            *slot = mix(state);
        }
        Runner {
            root: Words { s },
            initial: budget > 1,
        }
    }

    pub fn next_case(&mut self) -> Case {
        // With a multi-case budget, the minimal example precedes all random
        // draws and does not advance the parent stream.
        if self.initial {
            self.initial = false;
            return Case {
                words: Words { s: [0; 4] },
                weights: [0.0; 4],
                float_weights: [0.; 17],
                minimal: true,
            };
        }
        let mut s = [0u64; 4];
        for slot in &mut s {
            *slot = self.root.next();
        }
        let mut words = Words { s };
        let mut weights = [0.08, 0.8, 0.12, 2.2];
        let mut total = 0.0;
        for weight in &mut weights {
            *weight = words.gamma(*weight);
            total += *weight;
        }
        for weight in &mut weights {
            *weight /= total;
        }
        let mut float_weights = [0.; 17];
        let mut sum = 0.;
        for (i, w) in float_weights.iter_mut().enumerate() {
            *w = words.gamma(match i {
                9..=13 => 0.125,
                16 => 4.,
                _ => 0.25,
            });
            sum += *w;
        }
        for w in &mut float_weights {
            *w /= sum;
        }
        Case {
            words,
            weights,
            float_weights,
            minimal: false,
        }
    }
}

impl Case {
    pub fn unit(&mut self) -> f64 {
        self.words.fraction()
    }
    pub fn word(&mut self) -> u64 {
        self.words.next()
    }
    pub fn index(&mut self, n: usize) -> usize {
        self.words.index(n as u64)
    }
}

// Both signed widths use the same filtered landmark pools.
fn landmarks(lo: i128, hi: i128, large: bool) -> Vec<i128> {
    let mut pool = Vec::new();
    let mut add = |x: i128| {
        if lo <= x && x <= hi {
            pool.push(x);
        }
    };
    if large {
        let mut neighbours = |x: i128| {
            for y in [x - 1, x, x + 1] {
                add(y);
                add(-y);
            }
        };
        for bit in 16..=65 {
            neighbours(1i128 << bit);
        }
        // Powers of ten, factorials and primorials in the second pool.
        for x in [
            100000,
            1000000,
            10000000,
            100000000,
            1000000000,
            362880,
            3628800,
            39916800,
            479001600,
            510510,
            6469693230,
            304250263527210,
            32589158477190044730,
        ] {
            neighbours(x);
        }
        let mut decimal = 1000000000i128;
        for _ in 10..=19 {
            decimal *= 10;
            neighbours(decimal);
        }
        let mut factorial = 479001600i128;
        for k in 13..=20 {
            factorial *= k;
            neighbours(factorial);
        }
    } else {
        for x in -8..=8 {
            add(x);
        }
        for bit in 4..=13 {
            let x = 1i128 << bit;
            for y in [-x, 1 - x, x - 1, x] {
                add(y);
            }
        }
        for x in [
            -32768,
            32767,
            -2147483648,
            2147483647,
            (i64::MIN as i128),
            (i64::MAX as i128),
        ] {
            add(x);
        }
    }
    pool.sort_unstable();
    pool
}

const SCALE: f64 = 1.5128493557095921;
const RIGHT: f64 = 0.6996197804195076;
const EDGE: f64 = 0.4544300216602538;
const MASS: f64 = 0.09113995667949251;

fn cumulative(x: f64) -> f64 {
    if x.abs() <= 256.0 {
        return EDGE + MASS * ((x + 256.0) / 512.0);
    }
    let z = (1.0 + x.abs()).log2() / 13.0;
    let p = 0.5 + 0.5f64.copysign(x) * (z / (2.0 + z * z).sqrt());
    if x < 0.0 {
        SCALE * p
    } else {
        EDGE + MASS + SCALE * (p - RIGHT)
    }
}

/* origin: FreeBSD /usr/src/lib/msun/src/s_expm1.c */
/*
 * ====================================================
 * Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
 *
 * Developed at SunPro, a Sun Microsystems, Inc. business.
 * Permission to use, copy, modify, and distribute this
 * software is freely granted, provided that this notice
 * is preserved.
 * ====================================================
 */

// Positive integer quantile tails only. Adapted from libm 0.2.16
// src/math/expm1.rs (see LICENSE.libm). The noncentral branch has k >= 2.
fn tail_magnitude(input: f64) -> f64 {
    const LN2_HI: f64 = 6.93147180369123816490e-01; /* 0x3fe62e42, 0xfee00000 */
    const LN2_LO: f64 = 1.90821492927058770002e-10; /* 0x3dea39ef, 0x35793c76 */
    const INVLN2: f64 = 1.44269504088896338700e+00; /* 0x3ff71547, 0x652b82fe */
    /* Scaled Q's: Qn_here = 2**n * Qn_above, for R(2*z) where z = hxs = x*x/2: */
    const Q1: f64 = -3.33333333333331316428e-02; /* BFA11111 111110F4 */
    const Q2: f64 = 1.58730158725481460165e-03; /* 3F5A01A0 19FE5585 */
    const Q3: f64 = -7.93650757867487942473e-05; /* BF14CE19 9EAADBB7 */
    const Q4: f64 = 4.00821782732936239552e-06; /* 3ED0CFCA 86E65239 */
    const Q5: f64 = -2.01099218183624371326e-07; /* BE8AFDB7 6E09C32D */

    let k = (INVLN2 * input + 0.5) as i32;
    if k > 1023 {
        return f64::INFINITY;
    }
    let hi = input - k as f64 * LN2_HI;
    let lo = k as f64 * LN2_LO;
    let x = hi - lo;
    let correction = (hi - x) - lo;
    let half = 0.5 * x;
    let z = x * half;
    let r = 1.0 + z * (Q1 + z * (Q2 + z * (Q3 + z * (Q4 + z * Q5))));
    let t = 3.0 - r * half;
    let error = z * ((r - t) / (6.0 - x * t));
    let e = (x * (error - correction) - correction) - z;
    let scale = f64::from_bits(((1023 + k) as u64) << 52);
    let inverse = f64::from_bits(((1023 - k) as u64) << 52);
    if k > 56 {
        (x - e + 1.0) * scale - 1.0
    } else if k < 20 {
        (x - e + (1.0 - inverse)) * scale
    } else {
        (x - (e + inverse) + 1.0) * scale
    }
}

fn inverse(u: f64) -> f64 {
    if EDGE < u && u < EDGE + MASS {
        return -256.0 + 512.0 * ((u - EDGE) / MASS);
    }
    let p = if u <= EDGE {
        u / SCALE
    } else {
        RIGHT + (u - EDGE - MASS) / SCALE
    };
    let y = 13.0 * ((2.0 * p - 1.0) / (2.0 * p * (1.0 - p)).sqrt());
    tail_magnitude(y.abs() * 0.6931471805599453).copysign(y)
}

impl Case {
    pub fn boolean(&mut self, p: f64) -> Option<bool> {
        if !(0.0 <= p && p <= 1.0) {
            return None;
        }
        if p == 0.0 || p == 1.0 || self.minimal {
            return Some(p == 1.0);
        }
        Some(self.words.next() < (p * 18446744073709551616.0) as u64)
    }

    pub fn integer(&mut self, lo: i32, hi: i32) -> Option<i32> {
        let value = self.integer64(lo as i64, hi as i64)?;
        i32::try_from(value).ok()
    }

    pub fn integer64(&mut self, lo: i64, hi: i64) -> Option<i64> {
        let x = self.integer128(lo as i128, hi as i128)?;
        crate::replay_i64(lo, hi, i64::try_from(x).ok()?)
    }

    pub fn integer128(&mut self, lo: i128, hi: i128) -> Option<i128> {
        if lo > hi {
            return None;
        }
        if lo == hi {
            return Some(lo);
        }
        if self.minimal {
            return crate::project_i128(lo, hi, 0);
        }
        let u = self.words.fraction();
        let narrow = i64::try_from(lo).is_ok() && i64::try_from(hi).is_ok();
        let span = if narrow {
            crate::cardinality64(lo as i64, hi as i64) - 1
        } else {
            crate::span128(lo, hi)?
        };
        if span < 256 {
            let mut pool = landmarks(lo, hi, false);
            pool.extend(landmarks(lo, hi, true));
            pool.push(lo);
            pool.push(hi);
            pool.sort_unstable();
            pool.dedup();
            if u < (0.01 * pool.len() as f64).min(0.5) {
                return Some(pool[self.words.index(pool.len() as u64)]);
            }
        } else {
            let mut cutoff = self.weights[0];
            if u < cutoff {
                return Some([lo, hi, lo + 1, hi - 1][self.words.index(4)]);
            }
            for i in 1..=2 {
                cutoff += self.weights[i];
                if u < cutoff {
                    let pool = landmarks(lo, hi, i == 2);
                    if !pool.is_empty() {
                        return Some(pool[self.words.index(pool.len() as u64)]);
                    }
                }
            }
        }
        let left = cumulative(lo as f64 - 0.5);
        let mass = cumulative(hi as f64 + 0.5) - left;
        if mass < 1e-13 {
            let (word, extra) = self.words.uniform_words(span);
            return crate::sample128(lo, hi, word, extra);
        }
        let rounded = inverse(left + mass * self.words.fraction()).round() as i128;
        crate::project_i128(lo, hi, rounded)
    }
}

pub fn replay_offset(lo: i32, hi: i32, offset: u32) -> Option<i32> {
    if lo > hi || lo < -255 || hi > 255 || hi - lo >= 256 {
        return None;
    }
    if let Some(x) = crate::decode_offset((lo + 255) as u32, (hi + 255) as u32, offset) {
        Some(x as i32 - 255)
    } else {
        None
    }
}

#[test]
fn initial_example_does_not_consume_randomness() {
    let mut many = Runner::new(0, 32);
    let mut single = Runner::new(0, 1);
    assert_eq!(many.next_case().integer(-100, -1), Some(-1));
    assert_eq!(many.next_case().integer(-100, -1), Some(-22));
    assert_eq!(single.next_case().integer(-100, -1), Some(-22));
}

#[test]
fn replay_rejects_instead_of_clipping() {
    assert_eq!(replay_offset(-100, -1, 99), Some(-1));
    assert_eq!(replay_offset(-100, -1, 100), None);
    assert_eq!(cap_offset(100, 99), 99);
}

impl Case {
    // Variable-size collections use a low-byte coin, unlike weighted flags.
    pub fn continuation(&mut self, p: f64) -> bool {
        !self.minimal && (self.words.next() & 255) >= ((256.0 * (1.0 - p)) as u64).clamp(1, 255)
    }
}

impl Runner {
    // Mutation uses the parent stream before spawning a callback.
    pub fn choose(&mut self, count: usize) -> Option<usize> {
        if count == 0 || count > u32::MAX as usize {
            return None;
        }
        Some(self.root.index(count as u64))
    }

    pub fn copy_left(&mut self) -> bool {
        self.root.next() >> 63 != 0
    }
}

#[test]
fn uniform_product_carries() {
    assert_eq!(crate::scale_word(u128::MAX, u128::MAX), (1, u128::MAX - 1));
    assert_eq!(crate::scale_word(1 << 127, 2), (0, 1));
    assert_eq!(
        crate::scale_word(0xffffffff, 0xffffffff),
        (0xfffffffe00000001, 0)
    );
    // 3 * ((2^128-1)/3) leaves an all-ones residue.
    let word = u128::MAX / 3;
    assert!(crate::need_correction(u128::MAX, 3));
    assert_eq!(crate::uniform_index(word, 0, 3), 0);
    assert_eq!(crate::uniform_index(word, u128::MAX, 3), 1);
    let mut words = Words { s: [1, 2, 3, 4] };
    for count in [1, 2, 255, 256, 65537, 1 << 63, u64::MAX as u128, u128::MAX] {
        for _ in 0..512 {
            let (word, extra) = words.uniform_words(count - 1);
            assert!(crate::uniform_index(word, extra, count) < count);
        }
    }
}

impl Case {
    // Cloning consumes four words of the owner only. The child's mixture
    // is inherited, without a second round of gamma proposals.
    pub fn child(&mut self) -> Self {
        let mut s = [0; 4];
        for slot in &mut s {
            *slot = self.words.next();
        }
        Case {
            words: Words { s },
            weights: self.weights,
            float_weights: self.float_weights,
            minimal: self.minimal,
        }
    }
}

impl Case {
    pub fn tree_index(&mut self, count: u64) -> u64 {
        if self.minimal {
            return 0;
        }
        let first = self.words.next();
        let next = if crate::target_needs_word(first, count) {
            self.words.next()
        } else {
            0
        };
        crate::target_index(first, next, count)
    }
}

impl Case {
    pub fn sized_length(&mut self, lo: usize, hi: usize) -> usize {
        if lo >= hi || self.minimal {
            return lo;
        }
        let p = 1.0 - 1.0 / (2.0 + (lo.max(5) as f64).min((hi - lo) as f64 / 2.0));
        let u = self.words.fraction();
        if u == 0.0 {
            hi
        } else {
            hi.min(lo.saturating_add((u.ln() / p.ln()) as usize))
        }
    }
    pub fn sized_example(&mut self, n: usize) -> Option<usize> {
        if n == 0 || n > u32::MAX as usize {
            return None;
        }
        if self.minimal {
            Some(0)
        } else if self.words.fraction() < (n as f64 * 0.01).min(0.5) {
            Some(self.words.index(n as u64))
        } else {
            None
        }
    }
    pub fn bytes(&mut self, lo: usize, hi: usize) -> Option<Vec<u8>> {
        if lo > hi || hi > 1048576 {
            return None;
        }
        let mut examples = vec![vec![0; lo]];
        if lo == 0 && hi > 0 {
            examples.push(vec![0]);
        }
        if lo <= 1 && hi >= 1 {
            examples.push(vec![255]);
        }
        if let Some(i) = self.sized_example(examples.len()) {
            return Some(examples.remove(i));
        }
        let mut out = Vec::new();
        for _ in 0..self.sized_length(lo, hi) {
            out.push((self.words.next() >> 32) as u8);
        }
        Some(out)
    }
    pub fn alphabet_index(&mut self, size: u32, subset: bool) -> Option<u32> {
        if size == 0 {
            return None;
        }
        if !subset || size <= 256 {
            return Some(self.words.index(size as u64) as u32);
        }
        if self.words.fraction() < 0.2 {
            Some(256 + self.words.index((size - 256) as u64) as u32)
        } else {
            Some(self.words.index(256) as u32)
        }
    }
}

pub fn small_pool() -> Vec<i128> {
    landmarks(i128::MIN, i128::MAX, false)
}
impl Case {
    pub fn integer_weights(&self) -> [f64; 4] {
        self.weights
    }
    pub fn magnitude_bits(&mut self, radius: f64) -> usize {
        let a = cumulative(-0.5);
        let mass = cumulative(radius + 0.5) - a;
        let draw = inverse(a + self.unit() * mass).round().abs();
        ((draw.to_bits() >> 52) as usize).saturating_sub(1022)
    }
}

/// Test a deterministic predicate. On failure return (first, reduced).
/// Probe the closest value to zero, then bisect the failing side. This
/// preserves a witness even when failures are not monotone.
pub fn check_integer(
    seed: u64,
    budget: usize,
    lo: i32,
    hi: i32,
    mut holds: impl FnMut(i32) -> bool,
) -> Result<Option<(i32, i32)>, &'static str> {
    if budget == 0 || lo > hi {
        return Err("invalid budget or bounds");
    }
    let mut runner = Runner::new(seed, budget);
    for _ in 0..budget {
        let first = runner.next_case().integer(lo, hi).ok_or("unsupported interval")?;
        if holds(first) {
            continue;
        }
        let mut best = first;
        let mut good = crate::simplest(lo, hi);
        if best != good {
            if !holds(good) {
                best = good;
            } else {
                // Widen before subtraction so the extreme endpoints work.
                while (best as i64 - good as i64).abs() > 1 {
                    let mid = ((best as i64 + good as i64) / 2) as i32;
                    if holds(mid) {
                        good = mid;
                    } else {
                        best = mid;
                    }
                }
            }
        }
        if holds(best) {
            return Err("failure did not reproduce");
        }
        return Ok(Some((first, best)));
    }
    Ok(None)
}
