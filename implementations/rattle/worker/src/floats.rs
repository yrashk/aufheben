//! Choose in binary64. Only the public result is rounded to the requested width.
//! Categories adapted from implementations/rust/src/floats.rs (LICENSE.hegel).
use super::{Bounds, Draw, Json, Value};
use aufheben::stream::Case as Stream;
const MASK: u64 = (1 << 52) - 1;
const NEG_ZERO: u64 = 1 << 63;

struct Domain {
    lo: f64,
    hi: f64,
    snm: f64,
    normal: f64,
    tiny: f64,
    largest: f64,
    allow_nan: bool,
    allow_infinity: bool,
    exponent: i32,
    mantissa: u32,
}

impl Domain {
    fn new(width: u32, lo: f64, hi: f64) -> Option<Self> {
        let (exponent, mantissa, normal, tiny, largest) = match width {
            32 => (
                127,
                23,
                f32::MIN_POSITIVE as f64,
                f32::from_bits(1) as f64,
                f32::MAX as f64,
            ),
            64 => (1023, 52, f64::MIN_POSITIVE, f64::from_bits(1), f64::MAX),
            _ => return None,
        };
        if lo.total_cmp(&hi).is_gt()
            || lo.is_nan()
            || hi.is_nan()
            || (width == 32 && (lo != lo as f32 as f64 || hi != hi as f32 as f64))
        {
            return None;
        }
        let snm = if lo < normal && hi > -normal {
            tiny
        } else {
            normal
        };
        Some(Self {
            lo,
            hi,
            snm,
            allow_nan: lo == f64::NEG_INFINITY && hi == f64::INFINITY,
            allow_infinity: lo == f64::NEG_INFINITY || hi == f64::INFINITY,
            normal,
            tiny,
            largest,
            exponent,
            mantissa,
        })
    }
    fn valid(&self, x: f64) -> bool {
        use aufheben::{float_key, replay_float};
        let bits = x.to_bits();
        replay_float(
            bits,
            float_key(bits),
            float_key(self.lo.to_bits()),
            float_key(self.hi.to_bits()),
            self.snm.to_bits(),
            self.allow_nan,
        )
        .is_some()
    }
    fn simplest(&self) -> f64 {
        fn positive(a: f64, b: f64) -> f64 {
            if a.ceil() <= b {
                return a.ceil();
            }
            let mut bits = b.to_bits();
            while bits & MASK != 0 && bits & (bits - 1) >= a.to_bits() {
                bits &= bits - 1
            }
            f64::from_bits(bits)
        }
        if self.lo > 0. {
            positive(self.lo.max(self.snm), self.hi)
        } else if self.hi < 0. {
            -positive((-self.hi).max(self.snm), -self.lo)
        } else if self.hi == 0. {
            self.hi
        } else {
            0.
        }
    }
    fn bits(&self, x: f64) -> u64 {
        if self.mantissa == 23 {
            (x as f32).to_bits() as u64
        } else {
            x.to_bits()
        }
    }
    fn real(&self, n: u64) -> f64 {
        if self.mantissa == 23 {
            f32::from_bits(n as u32) as f64
        } else {
            f64::from_bits(n)
        }
    }
    fn open_lower(&self, x: f64) -> Option<f64> {
        if x == f64::INFINITY {
            return None;
        }
        let sign = self.bits(-0.);
        Some(self.real(aufheben::open_lower_bits(self.bits(x), sign)))
    }
    fn next(&self, x: f64) -> f64 {
        if self.mantissa == 52 && x.to_bits() == NEG_ZERO {
            return 0.;
        }
        if x == 0. {
            return self.tiny;
        }
        self.real(if x < 0. {
            self.bits(x) - 1
        } else {
            self.bits(x) + 1
        })
    }
    fn project(&self, x: f64) -> f64 {
        if self.mantissa == 52 || !x.is_finite() {
            return x;
        }
        let y = x as f32;
        if y.is_finite() {
            return y as f64;
        }
        let a = self.lo.max(-self.largest);
        let b = self.hi.min(self.largest);
        let t = (x.to_bits() & MASK) as f64 / MASK as f64;
        (a + (b - a) * t) as f32 as f64
    }
    fn sample(&self, r: &mut Stream) -> f64 {
        let u = r.unit();
        let mut cumulative = 0.;
        for i in 0..16 {
            cumulative += r.float_weights[i];
            if u < cumulative {
                if let Some(v) = self.category(r, i).filter(|&x| self.valid(x)) {
                    return v;
                }
                break;
            }
        }
        if flip(r) {
            if let Some(v) = self.signed(r, band) {
                return v;
            }
        }
        let t = r.unit();
        let v = self.lo.max(-f64::MAX) * (1. - t) + self.hi.min(f64::MAX) * t;
        if self.valid(v) {
            v
        } else {
            self.simplest()
        }
    }
    fn signed(
        &self,
        r: &mut Stream,
        mut draw: impl FnMut(&mut Stream, f64, f64) -> Option<f64>,
    ) -> Option<f64> {
        let first = flip(r);
        for neg in [first, !first] {
            let a = self.snm.max(if neg { -self.hi } else { self.lo });
            let b = f64::MAX.min(if neg { -self.lo } else { self.hi });
            if a <= b {
                if let Some(x) = draw(r, a, b) {
                    return Some(if neg { -x } else { x });
                }
            }
        }
        None
    }
    fn category(&self, r: &mut Stream, i: usize) -> Option<f64> {
        let (lo, hi, m, e) = (self.lo, self.hi, self.mantissa, self.exponent);
        let pick = |r: &mut Stream, values: &[f64]| {
            let mut pool = Vec::<f64>::new();
            for &x in values {
                if self.valid(x) && !pool.iter().any(|v| v.to_bits() == x.to_bits()) {
                    pool.push(x)
                }
            }
            (!pool.is_empty()).then(|| pool[r.index(pool.len())])
        };
        let range = |r: &mut Stream, start: f64, end: f64| {
            self.signed(r, |r, a, b| band(r, a.max(start), b.min(end)))
        };
        match i {
            0 => pick(
                r,
                &[lo, hi, self.next(lo), lo + 1., hi - 1., -self.next(-hi)],
            ),
            1 => range(r, self.normal, previous(0.1)),
            2 => range(r, self.tiny, self.normal - self.tiny),
            3 | 14 => self.signed(r, |r, a, b| {
                let l = self.bits(a);
                let h = self.bits(b.min(self.largest));
                if i == 3 {
                    let one = self.bits(1.);
                    let span = 1u64 << (m - 1 - r.index(m as usize) as u32);
                    let mut sides = [(one, one + span - 1), (one - 2 * span + 1, one - 1)];
                    if flip(r) {
                        sides.reverse()
                    }
                    for (x, y) in sides {
                        if l.max(x) <= h.min(y) {
                            return Some(self.real(between(r, l.max(x), h.min(y))));
                        }
                    }
                } else {
                    let first = ((l + (1 << m) - 1) >> m).max(1);
                    if first <= h >> m {
                        let v = between(r, first, h >> m) << m;
                        return Some(self.real(v - u64::from(flip(r) && v > l)));
                    }
                }
                None
            }),
            4 | 5 => self.signed(r, |r, a, b| {
                let (shift, min, max) = if i == 5 {
                    (0.5, 0., (1u64 << m) - 1)
                } else {
                    (0., 1., 1u64 << (m + 1))
                };
                let l = (a - shift).ceil().max(min);
                let h = (b - shift).floor().min(max as f64);
                if l > h {
                    return None;
                }
                let (l, h) = (l as u64, h as u64);
                let min_bits = 64 - l.leading_zeros();
                let k = min_bits + r.index((65 - h.leading_zeros() - min_bits) as usize) as u32;
                Some(between(r, l.max((1 << k) >> 1), h.min((1 << k) - 1)) as f64 + shift)
            }),
            6 => range(r, 2f64.powi(e), self.largest),
            7 | 8 => {
                let k = if i == 7 { (1 + e) / 2 } else { (1 - e) / 2 };
                range(
                    r,
                    2f64.powi(k - if i == 7 { 1 } else { 2 }),
                    previous(2f64.powi(k + 1)),
                )
            }
            9 if self.allow_nan => {
                let sign = u64::from(flip(r)) << 63;
                let payload = if flip(r) {
                    1 << 51
                } else {
                    between(r, 1, MASK)
                };
                Some(f64::from_bits(sign | 0x7ff0000000000000 | payload))
            }
            10 => pick(r, &[f64::INFINITY, f64::NEG_INFINITY]),
            11 => pick(r, &[self.largest, -self.largest]),
            12 => {
                let limit = (1u64 << (m + 1)) as f64;
                pick(r, &[limit, -limit])
            }
            13 => pick(r, &[0., -0.]),
            15 => {
                let decimal = flip(r);
                let q = if decimal {
                    10u64.pow(1 + r.index(8) as u32)
                } else {
                    2 * between(r, 1, 500) + 1
                };
                let mut n = between(r, 1, if decimal { 100 * q } else { 300 });
                if n % (if decimal { 5 } else { q }) == 0 {
                    n += 1
                }
                let x = if flip(r) { -(n as f64) } else { n as f64 } / q as f64;
                if self.valid(x) {
                    return Some(x);
                }
                if self.valid(-x) {
                    return Some(-x);
                }
                if (hi - lo).is_finite() {
                    let d = 2 * between(r, 1, 500) + 1;
                    return Some(lo + (hi - lo) * (between(r, 1, d - 1) as f64 / d as f64));
                }
                None
            }
            _ => None,
        }
    }
}

fn previous(x: f64) -> f64 {
    f64::from_bits(x.to_bits() - 1)
}
fn flip(r: &mut Stream) -> bool {
    r.word() >> 63 != 0
}
fn between(r: &mut Stream, lo: u64, hi: u64) -> u64 {
    let n = hi - lo + 1;
    let first = r.word();
    let second = if aufheben::target_needs_word(first, n) {
        r.word()
    } else {
        0
    };
    lo + aufheben::target_index(first, second, n)
}
fn band(r: &mut Stream, a: f64, b: f64) -> Option<f64> {
    if a > b {
        return None;
    }
    let (l, h) = (a.to_bits(), b.to_bits());
    let base = between(r, l >> 52, h >> 52) << 52;
    Some(f64::from_bits(between(
        r,
        base.max(l),
        (base + MASK).min(h),
    )))
}

fn wire(x: f64) -> String {
    let bits = x.to_bits();
    if x.is_finite() && bits != NEG_ZERO {
        format!("{x:?}")
    } else if bits >= NEG_ZERO {
        format!(r#"["float",["integer","{bits}"]]"#)
    } else {
        format!(r#"["float",{bits}]"#)
    }
}

impl Draw {
    pub(super) fn float(&mut self, p: &Json) -> Option<String> {
        let width = u32::try_from(p.int("width")?).ok()?;
        let bound = |k: &str, default| match p.get(k) {
            None => Some(default),
            Some(x) => x.number()?.parse::<f64>().ok(),
        };
        let lo = bound("lo", f64::NEG_INFINITY)?;
        let hi = bound("hi", f64::INFINITY)?;
        let mut d = Domain::new(width, lo, hi)?;
        let open = |k: &str| match p.get(k) {
            None => Some(false),
            Some(Json::Bool(b)) => Some(*b),
            _ => None,
        };
        let lower = open("lo_open")?;
        let upper = open("hi_open")?;
        if lower || upper {
            let a = if lower { d.open_lower(lo)? } else { lo };
            let b = if upper { -d.open_lower(-hi)? } else { hi };
            d = Domain::new(width, a, b)?;
        }
        let (lo, hi) = (d.lo, d.hi);
        let x = match self.prefix.get(self.tape.values.len()) {
            Some(Value::Float(bits)) if d.valid(f64::from_bits(*bits)) => f64::from_bits(*bits),
            Some(_) if self.case.is_some() => d.simplest(),
            Some(_) => return None,
            None => {
                let r = self.case.as_mut()?;
                if r.minimal {
                    d.simplest()
                } else {
                    d.sample(r)
                }
            }
        };
        self.tape.values.push(Value::Float(x.to_bits()));
        self.tape
            .bounds
            .push(Bounds::Float(width, lo.to_bits(), hi.to_bits()));
        self.nodes.push(format!(r#"{{"type":"float","value":{},"was_forced":false,"constraints":{{"min_value":{},"max_value":{},"allow_nan":{},"allow_infinity":{},"smallest_nonzero_magnitude":{}}}}}"#, wire(x), wire(lo), wire(hi), d.allow_nan, d.allow_infinity, wire(d.snm)));
        Some(format!(r#"["f64","{:016x}"]"#, d.project(x).to_bits()))
    }
}

#[test]
fn replay_preserves_payload_and_distinguishes_signed_zero() {
    use super::{blob, json, replay};
    let all = json::parse(r#"{"kind":"float","width":64}"#).unwrap();
    let positive = json::parse(r#"{"kind":"float","width":32,"lo":0.0}"#).unwrap();
    for bits in [NEG_ZERO, 0x7ff8000000000001, 0xfff0000000000011] {
        let input = blob::uncompressed(&[Value::Float(bits)]);
        let event = replay(&all, blob::decode(&input).unwrap()).unwrap();
        assert!(event.contains(&format!("{bits:016x}")));
        assert!(replay(&positive, vec![Value::Float(bits)]).is_none());
    }
    assert!(replay(&positive, vec![Value::Float(0)]).is_some());
    assert!(replay(&positive, vec![Value::Float(1)]).is_none());
}

#[test]
fn exclusive_float_replay() {
    use super::{json, replay};
    for width in [32, 64] {
        let p = json::parse(&format!(
            r#"{{"kind":"float","width":{width},"lo":-0.0,"lo_open":true,"hi":1,"hi_open":true}}"#
        )).unwrap();
        for x in [-0.0f64, 0.0, 1.0] {
            assert!(replay(&p, vec![Value::Float(x.to_bits())]).is_none());
        }
        let d = Domain::new(width, 0., 1.).unwrap();
        for x in [d.tiny, -d.open_lower(-1.).unwrap()] {
            assert!(replay(&p, vec![Value::Float(x.to_bits())]).is_some());
        }
    }
}
