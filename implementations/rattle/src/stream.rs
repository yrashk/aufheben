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
        self.s = [a ^ b ^ d, a ^ b ^ c, a ^ c ^ (b << 17), (b ^ d).rotate_left(45)];
        output
    }

    fn fraction(&mut self) -> f64 {
        (self.next() >> 11) as f64 / 9007199254740992.0
    }

    // The small-domain distribution does not use the gamma weights, but
    // it must start at exactly the word after their last accepted sample.
    fn skip_gamma(&mut self, shape: f64) {
        let raised = if shape < 1.0 { shape + 1.0 } else { shape };
        let d = raised - 1.0 / 3.0;
        let factor = 1.0 / (9.0 * d).sqrt();
        loop {
            let radius = (-2.0 * (1.0 - self.fraction()).ln()).sqrt();
            let normal = radius * (6.283185307179586 * self.fraction()).cos();
            let base = 1.0 + factor * normal;
            if base > 0.0 {
                let cube = base * base * base;
                let u = self.fraction();
                if u < 1.0 - 0.0331 * normal * normal * normal * normal
                    || u.ln() < 0.5 * normal * normal + d * (1.0 - cube + cube.ln())
                {
                    break;
                }
            }
        }
        if shape < 1.0 {
            self.next();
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
        Runner { root: Words { s }, initial: budget > 1 }
    }

    pub fn next_case(&mut self) -> Case {
        // With a multi-case budget, the minimal example precedes all random
        // draws and does not advance the parent stream.
        if self.initial {
            self.initial = false;
            return Case { words: Words { s: [0; 4] }, minimal: true };
        }
        let mut s = [0u64; 4];
        for slot in &mut s {
            *slot = self.root.next();
        }
        let mut words = Words { s };
        for shape in [0.08, 0.8, 0.12, 2.2] {
            words.skip_gamma(shape);
        }
        for i in 0..16 {
            words.skip_gamma(if i >= 9 && i <= 13 { 0.125 } else { 0.25 });
        }
        words.skip_gamma(4.0);
        Case { words, minimal: false }
    }
}

fn landmark(x: i32) -> bool {
    let magnitude = x.abs();
    magnitude <= 8 || magnitude == 15 || magnitude == 16 || magnitude == 31
        || magnitude == 32 || magnitude == 63 || magnitude == 64
        || magnitude == 127 || magnitude == 128
}

const EDGE: f64 = 0.4544300216602538;
const MASS: f64 = 0.09113995667949251;

fn cumulative(x: f64) -> f64 {
    EDGE + MASS * ((x + 256.0) / 512.0)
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

    // Only the linear segment of the central CDF with the small-span pool.
    pub fn integer(&mut self, lo: i32, hi: i32) -> Option<i32> {
        if lo > hi || lo < -255 || hi > 255 || hi - lo >= 256 {
            return None;
        }
        if lo == hi {
            return Some(lo);
        }
        if self.minimal {
            return Some(crate::simplest(lo, hi));
        }
        let mut pool = [0i32; 256];
        let mut size = 0;
        for x in lo..=hi {
            if x == lo || x == hi || landmark(x) {
                pool[size] = x;
                size += 1;
            }
        }
        // At most 35 distinct landmarks and endpoints. The probability
        // never reaches Hegel's 50 percent cap in this domain.
        if self.words.fraction() < 0.01 * size as f64 {
            return Some(pool[self.words.index(size as u64)]);
        }
        let left = cumulative(lo as f64 - 0.5);
        let right = cumulative(hi as f64 + 0.5);
        let quantile = left + (right - left) * self.words.fraction();
        let rounded = (-256.0 + 512.0 * ((quantile - EDGE) / MASS)).round() as i32;
        let offset = if rounded < lo { 0 } else { (rounded - lo) as u32 };
        crate::sample_interval((lo + 255) as u32, (hi + 255) as u32, offset).map(|x| x as i32 - 255)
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
        if count == 0 || count > u32::MAX as usize { return None; }
        Some(self.root.index(count as u64))
    }

    pub fn copy_left(&mut self) -> bool {
        self.root.next() >> 63 != 0
    }
}
