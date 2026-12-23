// SplitMix64, xoshiro256++ and the distribution schedule used by Aufheben.
use dashu_base::BitTest;
use dashu_int::{IBig, UBig};
use std::sync::LazyLock;

pub struct Stream {
    state: [u64; 4],
    weights: [f64; 4],
    pub(crate) float_weights: [f64; 17],
}

impl Stream {
    pub fn new(mut seed: u64) -> Self {
        let state = std::array::from_fn(|_| {
            seed = seed.wrapping_add(0x9e3779b97f4a7c15);
            let mut z = seed;
            z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
            z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
            z ^ (z >> 31)
        });
        Self {
            state,
            weights: [0.; 4],
            float_weights: [0.; 17],
        }
    }
    pub fn word(&mut self) -> u64 {
        let [a, b, c, d] = self.state;
        let value = a.wrapping_add(a.wrapping_add(d).rotate_left(23));
        let (c, d) = (c ^ a, d ^ b);
        self.state = [a ^ d, b ^ c, c ^ (b << 17), d.rotate_left(45)];
        value
    }
    pub(crate) fn unit(&mut self) -> f64 {
        (self.word() >> 11) as f64 / 9007199254740992.
    }
    fn gamma(&mut self, shape: f64) -> f64 {
        if shape < 1. {
            return self.gamma(shape + 1.) * self.unit().powf(1. / shape);
        }
        let d = shape - 1. / 3.;
        let c = 1. / (9. * d).sqrt();
        loop {
            let x = (-2. * (1. - self.unit()).ln()).sqrt()
                * (std::f64::consts::TAU * self.unit()).cos();
            let t = 1. + c * x;
            if t <= 0. {
                continue;
            }
            let v = t * t * t;
            let u = self.unit();
            if u < 1. - 0.0331 * x * x * x * x || u.ln() < 0.5 * x * x + d * (1. - v + v.ln()) {
                return d * v;
            }
        }
    }
    // A clone inherits both mixtures. Only a new root example resamples them.
    pub fn child(&mut self) -> Self {
        Self {
            state: std::array::from_fn(|_| self.word()),
            weights: self.weights,
            float_weights: self.float_weights,
        }
    }
    pub fn spawn(&mut self) -> Self {
        let mut child = Self {
            state: std::array::from_fn(|_| self.word()),
            weights: [0.; 4],
            float_weights: [0.; 17],
        };
        let draws = [0.08, 0.8, 0.12, 2.2].map(|a| child.gamma(a));
        let total = draws.iter().sum::<f64>();
        child.weights = draws.map(|x| x / total);
        // Float weights are initialized even for a single Boolean draw.
        let draws: [f64; 17] = std::array::from_fn(|i| {
            child.gamma(match i {
                9..=13 => 0.125,
                16 => 4.,
                _ => 0.25,
            })
        });
        let total = draws.iter().sum::<f64>();
        child.float_weights = draws.map(|x| x / total);
        child
    }
    fn pick(&mut self, values: &[i128]) -> i128 {
        values[self.index(values.len())]
    }
    pub fn coin(&mut self, p: f64) -> bool {
        self.word() & 255 >= ((256. * (1. - p)) as u64).clamp(1, 255)
    }
    pub fn index(&mut self, len: usize) -> usize {
        let n = u32::try_from(len).unwrap();
        let mut product = || (self.word() >> 32) * u64::from(n);
        let p = product();
        let mut i = p >> 32;
        if p as u32 > n.wrapping_neg() && (p as u32).overflowing_add((product() >> 32) as u32).1 {
            i += 1
        }
        i as usize
    }
    fn uniform(&mut self, n: u128) -> i128 {
        // Multiply a 128-bit variate by the range length, low word first.
        let mut product = || {
            let low = u128::from(self.word()) * n;
            let hi = u128::from(self.word()) * n + (low >> 64);
            (hi >> 64, (hi << 64) | u128::from(low as u64))
        };
        let (mut hi, lo) = product();
        if lo > n.wrapping_neg() && lo.overflowing_add(product().0).1 {
            hi += 1
        }
        hi as i128
    }
    pub fn integer(&mut self, lo: i128, hi: i128) -> i128 {
        if lo == hi {
            return lo;
        }
        let u = self.unit();
        let within = |xs: &'static Vec<i128>| {
            &xs[xs.partition_point(|x| *x < lo)..xs.partition_point(|x| *x <= hi)]
        };
        if hi.abs_diff(lo) < 256 {
            let mut pool = vec![lo, hi];
            for xs in POOLS.iter() {
                pool.extend_from_slice(within(xs))
            }
            pool.sort_unstable();
            pool.dedup();
            if u < 0.5f64.min(0.01 * pool.len() as f64) {
                return self.pick(&pool);
            }
        } else {
            let mut cut = self.weights[0];
            if u < cut {
                return self.pick(&[lo, hi, lo + 1, hi - 1]);
            }
            for (i, xs) in POOLS.iter().enumerate() {
                cut += self.weights[i + 1];
                let pool = within(xs);
                if u < cut && !pool.is_empty() {
                    return self.pick(pool);
                }
            }
        }
        let a = cdf(lo as f64 - 0.5);
        let b = cdf(hi as f64 + 0.5);
        if b - a < 1e-13 {
            let span = hi.abs_diff(lo);
            if span <= u64::MAX as u128 {
                return lo + self.uniform(span + 1);
            }
            // Multiply-high fallback for ranges too large for a u64 factor.
            let n = UBig::from(span) + UBig::ONE;
            let mut product = || {
                let low = self.word() as u128;
                UBig::from(low | ((self.word() as u128) << 64)) * &n
            };
            let mut p = product();
            let size = UBig::ONE << 128usize;
            if &p % &size > &size - &n {
                p += product() >> 128usize;
            }
            let offset = u128::try_from(p >> 128usize).unwrap();
            return lo.wrapping_add_unsigned(offset);
        }
        (inverse(a + self.unit() * (b - a)).round() as i128).clamp(lo, hi)
    }
}

static POOLS: LazyLock<[Vec<i128>; 2]> = LazyLock::new(|| {
    let mut a: Vec<_> = (-8..=8).collect();
    for k in 4..=13 {
        let x = 1i128 << k;
        a.extend([-x, 1 - x, x - 1, x]);
    }
    for k in [15, 31, 63] {
        let x = 1i128 << k;
        a.extend([-x, x - 1]);
    }
    let mut b = Vec::new();
    let mut add = |n: i128| {
        for x in n - 1..=n + 1 {
            b.extend([x, -x])
        }
    };
    for k in 16..=65 {
        add(1 << k)
    }
    for k in 5..=19 {
        add(10i128.pow(k))
    }
    for k in 9..=20 {
        add((1..=k).product())
    }
    for n in [510510, 6469693230, 304250263527210, 32589158477190044730] {
        add(n)
    }
    a.sort_unstable();
    b.sort_unstable();
    b.dedup();
    [a, b]
});

const RIGHT: f64 = 0.6996197804195076;
const ALPHA: f64 = 1.5128493557095921;
const BETA: f64 = 0.09113995667949251;
const EDGE: f64 = 0.4544300216602538;
fn cdf(x: f64) -> f64 {
    if x.abs() <= 256. {
        return EDGE + BETA * ((x + 256.) / 512.);
    }
    let z = (1. + x.abs()).log2() / 13.;
    let y = 0.5 + 0.5f64.copysign(x) * (z / (2. + z * z).sqrt());
    if x < 0. {
        ALPHA * y
    } else {
        EDGE + BETA + ALPHA * (y - RIGHT)
    }
}
fn inverse(u: f64) -> f64 {
    if EDGE < u && u < EDGE + BETA {
        return -256. + 512. * ((u - EDGE) / BETA);
    }
    let p = if u <= EDGE {
        u / ALPHA
    } else {
        RIGHT + (u - EDGE - BETA) / ALPHA
    };
    let y = 13. * ((2. * p - 1.) / (2. * p * (1. - p)).sqrt());
    libm::expm1(y.abs() * std::f64::consts::LN_2).copysign(y)
}

impl Stream {
    // Outside signed 128 bits, sample the magnitude's bit length first.
    // Each byte of the residual offset advances next_u32 independently.
    fn large_magnitude(&mut self, lo: &IBig, hi: &IBig) -> IBig {
        let center = (&IBig::ZERO).clamp(lo, hi).clone();
        let below = &center - lo;
        let above = hi - &center;
        let span = (&below).max(&above);
        let a = cdf(-0.5);
        let b = cdf(span.to_f64().value().min(f64::MAX) + 0.5);
        let draw = inverse(a + self.unit() * (b - a)).round().abs();
        // For a rounded nonnegative binary64, the biased exponent minus
        // 1022 is the number of integer bits. Saturation maps zero to zero.
        let bits = (((draw.to_bits() >> 52) as usize).saturating_sub(1022)).min(span.bit_len());
        let magnitude = if bits == 0 {
            IBig::ZERO
        } else {
            let base = IBig::ONE << (bits - 1);
            let room = (span - &base).min(&base - IBig::ONE);
            let n = room.bit_len();
            let mut bytes = vec![0u8; n.div_ceil(8)];
            loop {
                for byte in &mut bytes {
                    *byte = (self.word() >> 32) as u8;
                }
                if n % 8 != 0 {
                    bytes[n / 8] &= (1 << (n % 8)) - 1;
                }
                let offset = IBig::from(UBig::from_le_bytes(&bytes));
                if offset <= room {
                    break base + offset;
                }
            }
        };
        if magnitude <= below && (magnitude > above || self.word() >> 63 != 0) {
            center - magnitude
        } else {
            center + magnitude
        }
    }

    pub fn big_integer(&mut self, lo: &IBig, hi: &IBig) -> IBig {
        if lo == hi {
            return lo.clone();
        }
        if let (Ok(l), Ok(h)) = (i128::try_from(lo), i128::try_from(hi)) {
            return self.integer(l, h).into();
        }
        let u = self.unit();
        let span = hi - lo;
        let mut cut = self.weights[0];
        if u < cut {
            let mut pool = vec![lo.clone(), hi.clone()];
            if span > IBig::ONE {
                pool.push(lo + IBig::ONE);
            }
            if span > IBig::from(2) {
                pool.push(hi - IBig::ONE);
            }
            return pool.swap_remove(self.index(pool.len()));
        }
        cut += self.weights[1];
        let within = |v: &IBig| lo <= v && v <= hi;
        if u < cut {
            let mut pool: Vec<_> = POOLS[0]
                .iter()
                .copied()
                .map(IBig::from)
                .filter(within)
                .collect();
            if !pool.is_empty() {
                return pool.swap_remove(self.index(pool.len()));
            }
        }
        if u < cut + self.weights[2] {
            let mut pool: Vec<_> = (1..=128.min(span.bit_len()))
                .flat_map(|i| {
                    let p = IBig::ONE << i;
                    [-&p, p]
                })
                .filter(within)
                .collect();
            if !pool.is_empty() {
                pool.sort_unstable();
                return pool.swap_remove(self.index(pool.len()));
            }
        }
        self.large_magnitude(lo, hi)
    }
}
