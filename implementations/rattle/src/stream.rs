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
    minimal: bool,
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
        for i in 0..16 {
            words.gamma(if i >= 9 && i <= 13 { 0.125 } else { 0.25 });
        }
        words.gamma(4.0);
        Case {
            words,
            weights,
            minimal: false,
        }
    }
}

// Construct only the landmarks inside this interval. Use wider temporaries
// for neighbours of 2^31, including the asymmetric signed endpoints.
fn landmarks(lo: i32, hi: i32, large: bool) -> Vec<i32> {
    let mut pool = Vec::new();
    let mut add = |x: i64| {
        if lo as i64 <= x && x <= hi as i64 {
            pool.push(x as i32);
        }
    };
    if large {
        let mut neighbours = |x: i64| {
            for y in [x - 1, x, x + 1] {
                add(y);
                add(-y);
            }
        };
        for bit in 16..=31 {
            neighbours(1i64 << bit);
        }
        // Powers of ten, factorials and primorials in the second pool.
        for x in [
            100000, 1000000, 10000000, 100000000, 1000000000, 362880, 3628800, 39916800, 479001600,
            510510,
        ] {
            neighbours(x);
        }
    } else {
        for x in -8..=8 {
            add(x);
        }
        for bit in 4..=13 {
            let x = 1i64 << bit;
            for y in [-x, 1 - x, x - 1, x] {
                add(y);
            }
        }
        for x in [-32768, 32767, -2147483648, 2147483647] {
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
    (y.abs() * 0.6931471805599453).exp_m1().copysign(y)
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
        if lo > hi {
            return None;
        }
        if lo == hi {
            return Some(lo);
        }
        if self.minimal {
            return Some(crate::simplest(lo, hi));
        }
        let u = self.words.fraction();
        if hi as i64 - (lo as i64) < 256 {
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
            return None;
        }
        let rounded = inverse(left + mass * self.words.fraction()).round() as i32;
        crate::project_integer(lo, hi, rounded)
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
