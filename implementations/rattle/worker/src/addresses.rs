//! Network order follows libhegel special.rs (MIT, see LICENSE.hegel).
//! Each entry stores the network address and the number of host bits.
const V4: &[(u32, u8)] = &[
    (0x00000000, 24),
    (0x0a000000, 24),
    (0x64400000, 22),
    (0x7f000000, 24),
    (0xa9fe0000, 16),
    (0xac100000, 20),
    (0xc0000000, 8),
    (0xc0000000, 3),
    (0xc0000008, 0),
    (0xc0000009, 0),
    (0xc000000a, 0),
    (0xc00000aa, 0),
    (0xc00000ab, 0),
    (0xc0000200, 8),
    (0xc01fc400, 8),
    (0xc034c100, 8),
    (0xc0586300, 8),
    (0xc0a80000, 16),
    (0xc0af3000, 8),
    (0xc6120000, 17),
    (0xc6336400, 8),
    (0xcb007100, 8),
    (0xf0000000, 28),
    (0xffffffff, 0),
];

const V6: &[(u128, u8)] = &[
    (0x00000000000000000000000000000001, 0),
    (0x00000000000000000000000000000000, 0),
    (0x00000000000000000000ffff00000000, 32),
    (0x0064ff9b000000000000000000000000, 32),
    (0x0064ff9b000100000000000000000000, 80),
    (0x01000000000000000000000000000000, 64),
    (0x20010000000000000000000000000000, 105),
    (0x20010000000000000000000000000000, 96),
    (0x20010001000000000000000000000001, 0),
    (0x20010001000000000000000000000002, 0),
    (0x20010002000000000000000000000000, 80),
    (0x20010003000000000000000000000000, 96),
    (0x20010004011200000000000000000000, 80),
    (0x20010010000000000000000000000000, 100),
    (0x20010020000000000000000000000000, 100),
    (0x20010db8000000000000000000000000, 96),
    (0x20020000000000000000000000000000, 112),
    (0x2620004f800000000000000000000000, 80),
    (0xfc000000000000000000000000000000, 121),
    (0xfe800000000000000000000000000000, 118),
];

use super::{Draw, Json, Value};

impl Draw {
    fn field(&mut self, bits: u8) -> Option<u128> {
        Some(self.wide(0, (1i128 << bits) - 1, false)? as u128)
    }
    fn v4(&mut self, p: &Json) -> Option<String> {
        let addr = match p.get("base") {
            None | Some(Json::Null) if self.field(1)? == 0 => {
                let mut x = 0u32;
                for _ in 0..4 {
                    x = x * 256 + self.field(8)? as u32;
                }
                x
            }
            None | Some(Json::Null) => {
                let (base, bits) = V4[self.integer(0, V4.len() as i64 - 1)? as usize];
                base + self.field(bits)? as u32
            }
            Some(_) => {
                let base = u32::try_from(p.int("base")?).ok()?;
                let bits = u32::try_from(p.int("prefix")?).ok()?;
                let mask = (1i64 << 32u32.checked_sub(bits)?) - 1;
                if base as i64 & mask != 0 {
                    return None;
                }
                self.integer(base as i64, base as i64 + mask)? as u32
            }
        };
        let [a, b, c, d] = addr.to_be_bytes();
        Some(format!(r#""{a}.{b}.{c}.{d}""#))
    }
    pub(super) fn address(&mut self, p: &Json, kind: &str) -> Option<String> {
        let x = match kind {
            "ipv4" => return self.v4(p),
            "ipv6" => {
                if p.get("mixed") == Some(&Json::Bool(true)) && self.field(1)? == 0 {
                    return self.v4(p);
                }
                if self.field(1)? == 0 {
                    (self.field(64)? << 64) | self.field(64)?
                } else {
                    let (base, bits) = V6[self.integer(0, V6.len() as i64 - 1)? as usize];
                    base + self.field(bits)?
                }
            }
            "uuid" => {
                let v = u128::try_from(p.int("version")?).ok()?;
                let allow = p.get("allow_nil") == Some(&Json::Bool(true));
                if v > 5 || (allow && v != 0) {
                    return None;
                }
                if allow {
                    let nil = match self.prefix.get(self.tape.values.len()) {
                        Some(Value::Flag(b)) => *b,
                        None => self.case.as_mut()?.boolean(0.1)?,
                        _ => return None,
                    };
                    if self.flag(0.1, nil, false) {
                        return Some(format!(r#""{:032x}""#, 0));
                    }
                }
                let x = (self.field(64)? << 64) | self.field(64)?;
                if v == 0 {
                    x.max(1)
                } else {
                    (x & !((15u128 << 76) | (3u128 << 62))) | (v << 76) | (2u128 << 62)
                }
            }
            _ => return None,
        };
        Some(format!(r#""{x:032x}""#))
    }
}

#[test]
fn internal_octets_are_not_copy_spans() {
    use super::{generate, json};
    let p = json::parse(r#"{"kind":"ipv4"}"#).unwrap();
    let run = json::parse(&generate(&p, 6260705757531687057, 11).unwrap()).unwrap();
    assert_eq!(
        run.get("trace").unwrap().array().unwrap()[10]
            .get("draws")
            .unwrap()
            .encode(),
        r#"["192.0.0.9"]"#
    );
}
