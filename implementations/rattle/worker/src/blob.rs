// Uncompressed Hegel envelopes. Integer record 10 stores the shortest
// nonempty signed little-endian representation, including its sign bit.
use super::Value;
const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn base64(bytes: &[u8]) -> String {
    let mut out = String::new();
    for block in bytes.chunks(3) {
        let bits = (u32::from(block[0]) << 16)
            | (u32::from(block.get(1).copied().unwrap_or(0)) << 8)
            | u32::from(block.get(2).copied().unwrap_or(0));
        for i in 0..4 {
            out.push(if i > block.len() {
                '='
            } else {
                ALPHABET[((bits >> (18 - 6 * i)) & 63) as usize] as char
            });
        }
    }
    out
}

fn unbase64(text: &str) -> Option<Vec<u8>> {
    if text.len() % 4 != 0 || text.len() > 1 << 20 {
        return None;
    }
    let mut out = Vec::new();
    let mut bits = 0u32;
    let mut count = 0;
    for b in text.bytes() {
        if b == b'=' {
            break;
        }
        let idx = ALPHABET.iter().position(|x| *x == b)?;
        bits = (bits << 6) | idx as u32;
        count += 6;
        if count >= 8 {
            count -= 8;
            out.push((bits >> count) as u8);
        }
    }
    if base64(&out) != text {
        return None;
    }
    Some(out)
}

pub fn encode(values: &[Value]) -> String {
    let mut bytes = vec![0];
    bytes.extend_from_slice(&(values.len() as u32).to_le_bytes());
    for v in values {
        match *v {
            Value::Flag(x) => bytes.extend_from_slice(&[1, aufheben::flag_byte(x)]),
            Value::Int(x) => {
                bytes.extend_from_slice(&[0, 10]);
                let width = aufheben::signed_width(x);
                bytes.extend_from_slice(&width.to_le_bytes());
                if let Some(byte) = aufheben::encode_i8(x) {
                    bytes.push(byte);
                } else {
                    bytes.extend_from_slice(&x.to_le_bytes()[..width as usize]);
                }
            }
        }
    }
    base64(&bytes)
}

struct Input<'a>(&'a [u8]);
impl Input<'_> {
    fn take(&mut self, n: usize) -> Option<&[u8]> {
        let bytes = self.0.get(..n)?;
        self.0 = &self.0[n..];
        Some(bytes)
    }
    fn byte(&mut self) -> Option<u8> {
        Some(self.take(1)?[0])
    }
    fn size(&mut self) -> Option<usize> {
        Some(u32::from_le_bytes(self.take(4)?.try_into().ok()?) as usize)
    }
    fn integer(&mut self) -> Option<i32> {
        let tag = self.byte()?;
        let size = match tag {
            0..=9 => 1 << (tag % 5),
            10 => self.size()?,
            _ => return None,
        };
        let signed = tag < 5 || tag == 10;
        let bytes = self.take(size)?;
        if signed && size == 1 {
            return Some(aufheben::decode_i8(bytes[0]));
        }
        let mut n = if signed && *bytes.last()? >= 128 {
            -1i32
        } else {
            0
        };
        for &b in bytes.iter().rev() {
            n = n.checked_mul(256)?.checked_add(i32::from(b))?;
        }
        Some(n)
    }
}

pub fn decode(blob: &str) -> Option<Vec<Value>> {
    let bytes = unbase64(blob)?;
    let mut src = Input(&bytes);
    if src.byte()? != 0 {
        return None;
    }
    let count = src.size()?;
    let mut values = Vec::new();
    for _ in 0..count {
        values.push(match src.byte()? {
            0 => Value::Int(src.integer()?),
            1 => Value::Flag(aufheben::read_flag(src.byte()?)?),
            _ => return None,
        });
    }
    if !src.0.is_empty() {
        return None;
    }
    Some(values)
}

#[test]
fn signs_and_lengths() {
    for x in [
        i32::MIN,
        -8388609,
        -32769,
        -129,
        -128,
        -1,
        0,
        1,
        127,
        128,
        32768,
        8388608,
        i32::MAX,
    ] {
        let values = vec![Value::Int(x), Value::Flag(true), Value::Flag(false)];
        assert!(decode(&encode(&values)) == Some(values));
    }
    assert_eq!(encode(&[Value::Int(3)]), "AAEAAAAACgEAAAAD");
    for bad in [
        "",
        "AA==",
        "AAEAAAAACgEAAAA",
        "AAEAAAAACgEAAAAD=",
        "AAEAAAABAg==",
    ] {
        assert!(decode(bad).is_none());
    }
}
