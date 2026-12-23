// Canonical signed magnitude, least significant byte first. Zero has no
// limbs and a positive sign. Only the codec uses two's complement.
use super::{Json, Value};
use std::cmp::Ordering;

#[derive(Clone, Debug, Hash, Default, PartialEq, Eq)]
pub struct Big {
    neg: bool,
    bytes: Vec<u8>,
}

impl Ord for Big {
    fn cmp(&self, other: &Self) -> Ordering {
        match (self.neg, other.neg) {
            (false, true) => Ordering::Greater,
            (true, false) => Ordering::Less,
            (true, true) => other.magnitude_cmp(self),
            _ => self.magnitude_cmp(other),
        }
    }
}
impl PartialOrd for Big {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Big {
    fn new(neg: bool, mut bytes: Vec<u8>) -> Self {
        while bytes.last() == Some(&0) {
            bytes.pop();
        }
        Self {
            neg: neg && !bytes.is_empty(),
            bytes,
        }
    }
    fn magnitude_cmp(&self, b: &Self) -> Ordering {
        self.bytes
            .len()
            .cmp(&b.bytes.len())
            .then_with(|| self.bytes.iter().rev().cmp(b.bytes.iter().rev()))
    }
    pub fn from(x: i128) -> Self {
        Self::new(x < 0, x.unsigned_abs().to_le_bytes().to_vec())
    }
    pub fn get(p: &Json, key: &str) -> Option<Self> {
        Self::parse(p.get(key)?)
    }
    pub fn parse(x: &Json) -> Option<Self> {
        let s = x.number()?;
        if let Ok(n) = s.parse::<i128>() {
            return Some(Self::from(n));
        }
        let digits = s.strip_prefix('-').unwrap_or(s);
        if digits.is_empty() || digits.len() > 4096 {
            return None;
        }
        let mut bytes = Vec::new();
        for d in digits.bytes() {
            if d < b'0' || d > b'9' {
                return None;
            }
            let carry = aufheben::append_decimal(&mut bytes, d - b'0');
            if carry != 0 {
                bytes.push(carry)
            }
        }
        Some(Self::new(s.starts_with('-'), bytes))
    }
    pub fn small(&self) -> Option<i128> {
        if self.bytes.len() > 16 {
            return None;
        }
        let mut a = [0; 16];
        a[..self.bytes.len()].copy_from_slice(&self.bytes);
        let n = u128::from_le_bytes(a);
        if self.neg && n == 1 << 127 {
            return Some(i128::MIN);
        }
        let x = i128::try_from(n).ok()?;
        Some(if self.neg { -x } else { x })
    }
    pub fn wire(&self) -> String {
        if let Some(n) = self.small() {
            return super::wide::wire(n);
        }
        let mut a = self.bytes.clone();
        let mut digits = Vec::new();
        while !a.is_empty() {
            let mut carry = 0u16;
            for x in a.iter_mut().rev() {
                let n = carry * 256 + u16::from(*x);
                *x = (n / 10) as u8;
                carry = n % 10;
            }
            digits.push((b'0' + carry as u8) as char);
            while a.last() == Some(&0) {
                a.pop();
            }
        }
        if self.neg {
            digits.push('-');
        }
        let text: String = digits.into_iter().rev().collect();
        format!(r#"["integer","{text}"]"#)
    }
    pub fn negative(&self) -> Self {
        Self::new(!self.neg, self.bytes.clone())
    }
    pub fn plus(&self, b: &Self) -> Self {
        if self.magnitude_cmp(b) == Ordering::Less {
            return b.plus(self);
        }
        let subtract = self.neg != b.neg;
        let mut out = self.bytes.clone();
        let right = b.bytes.as_slice();
        let digits = out.as_mut_slice();
        assert!(right.len() <= digits.len());
        let carry = aufheben::combine_limbs(digits, right, subtract);
        if !subtract {
            out.push(carry)
        }
        Self::new(self.neg, out)
    }
    pub fn minus(&self, b: &Self) -> Self {
        self.plus(&b.negative())
    }
    pub fn distance(&self, origin: &Self) -> Option<i64> {
        i64::try_from(self.minus(origin).small()?).ok()
    }
    pub fn multiple(&self, d: u64) -> Option<bool> {
        let digits: Vec<u8> = self.bytes.iter().rev().copied().collect();
        Some(aufheben::magnitude_mod(&digits, d)? == 0)
    }
    pub fn decode(mut a: Vec<u8>, signed: bool) -> Self {
        let neg = signed && a.last().copied().unwrap_or(0) >= 128;
        if neg {
            aufheben::complement(&mut a);
        }
        Self::new(neg, a)
    }
    pub fn encode(&self) -> Vec<u8> {
        let mut a = self.bytes.clone();
        if self.neg {
            aufheben::complement(&mut a);
        }
        if a.is_empty() || (a.last().copied().unwrap_or(0) >= 128) != self.neg {
            a.push(if self.neg { 255 } else { 0 })
        }
        a
    }
    pub fn value(&self) -> Value {
        match self.small() {
            Some(x) => Value::number(x),
            None => Value::Big(self.clone()),
        }
    }
    pub fn read(v: &Value) -> Option<Self> {
        match v {
            Value::Big(x) => Some(x.clone()),
            _ => Some(Self::from(v.signed()?)),
        }
    }
    fn bits(&self) -> usize {
        match self.bytes.last() {
            None => 0,
            Some(b) => 8 * self.bytes.len() - b.leading_zeros() as usize,
        }
    }
    fn power(k: usize) -> Self {
        let mut a = vec![0; k / 8 + 1];
        a[k / 8] = 1 << (k % 8);
        Self::new(false, a)
    }
    fn approximate(&self) -> f64 {
        if self.bits() > 1024 {
            return f64::MAX;
        }
        let mut n = 0.;
        for &x in self.bytes.iter().rev() {
            n = n * 256. + f64::from(x)
        }
        n.min(f64::MAX)
    }
}

// Distribution and byte consumption follow the Aufheben Rust sampler
// (implementations/rust/src/stream.rs) with local arithmetic and pools.
use super::{Bounds, Case, Draw};

impl Big {
    fn sample(r: &mut Case, lo: &Self, hi: &Self) -> Self {
        let center = Self::default().clamp(lo.clone(), hi.clone());
        if r.minimal || lo == hi {
            return center;
        }
        let span = hi.minus(lo);
        let u = r.unit();
        let weights = r.integer_weights();
        let mut cut = weights[0];
        let one = Self::from(1);
        if u < cut {
            let mut pool = vec![lo.clone(), hi.clone()];
            if span > one {
                pool.push(lo.plus(&one))
            }
            if span > Self::from(2) {
                pool.push(hi.minus(&one))
            }
            return pool.swap_remove(r.index(pool.len()));
        }
        let inside = |x: &Self| lo <= x && x <= hi;
        cut += weights[1];
        if u < cut {
            let mut pool: Vec<_> = aufheben::stream::small_pool()
                .into_iter()
                .map(Self::from)
                .filter(inside)
                .collect();
            if !pool.is_empty() {
                return pool.swap_remove(r.index(pool.len()));
            }
        }
        if u < cut + weights[2] {
            let mut pool = Vec::new();
            for k in 1..=128.min(span.bits()) {
                let power = Self::power(k);
                for v in [power.negative(), power] {
                    if inside(&v) {
                        pool.push(v)
                    }
                }
            }
            if !pool.is_empty() {
                pool.sort_unstable();
                return pool.swap_remove(r.index(pool.len()));
            }
        }
        let below = center.minus(lo);
        let above = hi.minus(&center);
        let radius = (&below).max(&above);
        let bits = r.magnitude_bits(radius.approximate()).min(radius.bits());
        let magnitude = if bits == 0 {
            Self::default()
        } else {
            let base = Self::power(bits - 1);
            let room = radius.minus(&base).min(base.minus(&one));
            let n = room.bits();
            loop {
                let mut bytes = vec![0; (n + 7) / 8];
                for x in &mut bytes {
                    *x = (r.word() >> 32) as u8
                }
                if n % 8 != 0 {
                    bytes[n / 8] &= (1 << (n % 8)) - 1
                }
                let offset = Self::new(false, bytes);
                if offset <= room {
                    break base.plus(&offset);
                }
            }
        };
        if magnitude <= below && (magnitude > above || r.word() >> 63 != 0) {
            center.minus(&magnitude)
        } else {
            center.plus(&magnitude)
        }
    }
}
impl Draw {
    pub(super) fn number(&mut self, lo: Big, hi: Big) -> Option<String> {
        Some(self.number_value(lo, hi, false)?.1)
    }

    pub(super) fn number_value(
        &mut self,
        lo: Big,
        hi: Big,
        dependent: bool,
    ) -> Option<(Big, String)> {
        if let (Some(l), Some(h)) = (lo.small(), hi.small()) {
            let x = self.wide(l, h, dependent)?;
            return Some((Big::from(x), super::wide::wire(x)));
        }
        if lo > hi {
            return None;
        }
        let span = self.tape.start("raw.int");
        let x = match self.prefix.get(self.tape.values.len()) {
            Some(v) => {
                let x = Big::read(v)?;
                if lo <= x && x <= hi {
                    x
                } else if dependent && self.case.is_some() {
                    // Only generation can repair a stale dependent prefix.
                    Big::default().clamp(lo.clone(), hi.clone())
                } else {
                    return None;
                }
            }
            None => Big::sample(self.case.as_mut()?, &lo, &hi),
        };
        let (a, b, v) = (lo.wire(), hi.wire(), x.wire());
        self.tape.values.push(x.value());
        self.tape.bounds.push(Bounds::Big(lo, hi));
        self.tape.end(span);
        self.nodes.push(format!(r#"{{"type":"integer","value":{v},"was_forced":false,"constraints":{{"min_value":{a},"max_value":{b},"weights":null,"shrink_towards":0}}}}"#));
        Some((x, v))
    }
}

pub fn verdict(p: &Json, draws: &str, replay: bool) -> Option<&'static str> {
    let mut sum = Big::default();
    for x in super::json::parse(draws)?.array()? {
        let n = match x {
            Json::Bool(b) => Big::from(i128::from(*b)),
            _ => Big::parse(x)?,
        };
        sum = sum.plus(&n);
    }
    if p.get("even_only") == Some(&Json::Bool(true)) && !sum.multiple(2)? {
        return Some("reject");
    }
    if let Some(d) = p.get("multiple_of") {
        if !sum.multiple(d.number()?.parse::<i64>().ok()?.unsigned_abs())? {
            return Some("reject");
        }
    }
    if p.get("fail_at").is_none() {
        return if replay { None } else { Some("pass") };
    }
    let fails = sum >= Big::get(p, "fail_at")?
        && (p.get("fail_through").is_none() || sum <= Big::get(p, "fail_through")?);
    Some(if fails { "fail" } else { "pass" })
}

#[test]
fn signed_boundaries_and_decimal_round_trip() {
    use super::{blob, json};
    let one = Big::from(1);
    for n in [7, 8, 15, 31, 63, 64, 127, 128, 129, 255, 511, 1024] {
        let edge = Big::power(n);
        for x in [edge.minus(&one), edge.clone(), edge.plus(&one)] {
            for v in [x.negative(), x.clone()] {
                let encoded = v.encode();
                assert_eq!(Big::decode(encoded.clone(), true), v);
                if encoded.len() > 1 {
                    assert_ne!(Big::decode(encoded[..encoded.len() - 1].to_vec(), true), v)
                }
                assert_eq!(Big::parse(&json::parse(&v.wire()).unwrap()).unwrap(), v);
                assert_eq!(v.plus(&v.negative()), Big::default());
                let tape = blob::uncompressed(&[v.value()]);
                assert!(blob::decode(&tape).unwrap() == vec![v.value()]);
            }
        }
    }
}

#[test]
fn long_divisibility() {
    let edge = Big::power(4096);
    let ones = edge.minus(&Big::from(1));
    for x in [ones.negative(), ones] {
        assert_eq!(x.multiple(0), None);
        assert_eq!(x.multiple(u64::MAX), Some(true));
        assert_eq!(x.multiple(2), Some(false));
    }
    assert_eq!(edge.multiple(u64::MAX), Some(false));
    assert_eq!(Big::default().multiple(1), Some(true));
    assert_eq!(aufheben::magnitude_mod(&[1, 2], 257), Some(1));
}

#[test]
fn whole_limb_chains() {
    for n in [1, 2, 15, 16, 17, 128, 512] {
        let mut a = vec![255; n];
        let mut b = vec![1];
        assert!(b.len() <= a.len());
        assert_eq!(aufheben::combine_limbs(&mut a, &b, false), 1);
        assert_eq!(a, vec![0; n]);
        assert!(b.len() <= a.len());
        assert_eq!(aufheben::combine_limbs(&mut a, &b, true), 0);
        assert_eq!(a, vec![255; n]);
        assert_eq!(aufheben::append_decimal(&mut a, 9), 9);
        assert_eq!(a, vec![255; n]);
        b.resize(n, 0);
        assert_eq!(aufheben::complement(&mut a), 0);
        assert_eq!(a, b);
        assert_eq!(aufheben::complement(&mut a), 0);
        assert_eq!(a, vec![255; n]);
    }
    let mut empty = [];
    assert_eq!(aufheben::complement(&mut empty), 1);
    assert_eq!(aufheben::append_decimal(&mut empty, 7), 7);
}

#[test]
fn dependent_translation() {
    use super::{generate, json, replay};
    let anchor = Big::power(258);
    let top = anchor.plus(&Big::from(2));
    let p = json::parse(&format!(
        r#"{{"kind":"dependent","lo":{},"hi":{}}}"#,
        anchor.wire(),
        top.wire()
    ))
    .unwrap();
    assert!(generate(&p, 1471009, 11).is_some());
    let mid = anchor.plus(&Big::from(1));
    let valid = vec![top.value(), mid.value(), mid.value()];
    let invalid = vec![top.value(), mid.value(), anchor.value()];
    assert!(replay(&p, valid).unwrap().contains(&mid.wire()));
    assert!(replay(&p, invalid).is_none());
}
