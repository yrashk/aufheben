// Hegel V1 envelopes. Integer record 10 stores the shortest
// nonempty signed little-endian representation, including its sign bit.
use super::Value;
const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub(super) fn base64(bytes: &[u8]) -> String {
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

fn raw(values: &[Value]) -> Vec<u8> {
    let mut bytes = vec![0];
    write_records(values, &mut bytes);
    bytes
}

fn write_records(values: &[Value], bytes: &mut Vec<u8>) {
    bytes.extend_from_slice(&(values.len() as u32).to_le_bytes());
    for v in values {
        match *v {
            Value::Float(bits) => {
                bytes.push(2);
                bytes.extend_from_slice(&bits.to_le_bytes());
            }
            Value::Bytes(ref data) => {
                bytes.push(3);
                bytes.extend_from_slice(&(data.len() as u32).to_le_bytes());
                bytes.extend_from_slice(data);
            }
            Value::Text(ref codes) => {
                bytes.push(4);
                bytes.extend_from_slice(&(codes.len() as u32).to_le_bytes());
                for c in codes {
                    bytes.extend_from_slice(&c.to_le_bytes());
                }
            }
            Value::Child(ref child) => {
                bytes.push(5);
                write_records(child, bytes);
            }
            Value::Flag(x) => bytes.extend_from_slice(&[1, aufheben::flag_byte(x)]),
            Value::Big(ref x) => {
                let data = x.encode();
                bytes.extend_from_slice(&[0, 10]);
                bytes.extend_from_slice(&(data.len() as u32).to_le_bytes());
                bytes.extend_from_slice(&data);
            }
            Value::Wide(x) => {
                bytes.extend_from_slice(&[0, 10]);
                let bits = if x < 0 { !x } else { x };
                let width = 1 + (128 - bits.leading_zeros()) / 8;
                bytes.extend_from_slice(&width.to_le_bytes());
                bytes.extend_from_slice(&x.to_le_bytes()[..width as usize]);
            }
            Value::Int(x) => {
                bytes.extend_from_slice(&[0, 10]);
                let width = aufheben::signed_width64(x);
                bytes.extend_from_slice(&width.to_le_bytes());
                bytes.extend_from_slice(&x.to_le_bytes()[..width as usize]);
            }
        }
    }
}

#[cfg(test)]
pub fn uncompressed(values: &[Value]) -> String {
    base64(&raw(values))
}

pub fn encode(values: &[Value]) -> String {
    let bytes = raw(values);
    if let Some(packed) = super::deflate::pack(&bytes[1..]) {
        return base64(&packed);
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
    fn integer(&mut self) -> Option<Value> {
        let tag = self.byte()?;
        let size = match tag {
            0..=9 => 1 << (tag % 5),
            10 => self.size()?,
            _ => return None,
        };
        let signed = tag < 5 || tag == 10;
        let bytes = self.take(size)?;
        if signed && size == 1 {
            return Some(Value::Int(i64::from(aufheben::decode_i8(bytes[0]))));
        }
        Some(super::big::Big::decode(bytes.to_vec(), signed).value())
    }
}

// Only a prefix can be requested. Validate the full declared structure,
// including nested clones, without interpreting unused text as Unicode.
fn records(src: &mut Input<'_>, depth: usize, prefix: &mut Vec<Value>) -> Option<()> {
    if depth > 100 {
        return None;
    }
    let count = src.size()?;
    for _ in 0..count {
        match src.byte()? {
            0 => {
                let x = src.integer()?;
                prefix.push(x);
            }
            1 => {
                let x = aufheben::v1_flag(src.byte()?);
                prefix.push(Value::Flag(x));
            }
            2 => {
                let bits = u64::from_le_bytes(src.take(8)?.try_into().ok()?);
                prefix.push(Value::Float(bits));
            }
            tag @ (3 | 4) => {
                let n = src.size()?;
                let bytes = src.take(if tag == 4 { n.checked_mul(4)? } else { n })?;
                if tag == 3 {
                    prefix.push(Value::Bytes(bytes.to_vec()));
                } else {
                    let mut codes = Vec::new();
                    for chunk in bytes.chunks(4) {
                        codes.push(u32::from_le_bytes(chunk.try_into().ok()?));
                    }
                    prefix.push(Value::Text(codes));
                }
            }
            5 => {
                let mut child = Vec::new();
                records(src, depth + 1, &mut child)?;
                prefix.push(Value::Child(child));
            }
            _ => return None,
        }
    }
    Some(())
}

// Rattle's verified decoder accepts exactly one complete zlib stream.
// V1 ignores a suffix. Bound the additional work on malformed inputs by
// probing only short prefixes, each of which must pass checksum validation.
#[cfg(not(feature = "compat"))]
fn first_stream(body: &[u8]) -> Option<Vec<u8>> {
    format::decode(body)
        .or_else(|| (8..body.len().min(301)).find_map(|end| format::decode(&body[..end])))
}

pub fn decode(blob: &str) -> Option<Vec<Value>> {
    let bytes = unbase64(blob)?;
    #[cfg(not(feature = "compat"))]
    let expanded;
    let raw = match bytes.split_first()? {
        (0, body) => body,
        #[cfg(not(feature = "compat"))]
        (1, body) if body.len() <= 16384 => {
            expanded = first_stream(body)?;
            expanded.as_slice()
        }
        _ => return None,
    };
    let mut values = Vec::new();
    records(&mut Input(raw), 0, &mut values)?;
    Some(values)
}

#[test]
fn signs_and_lengths() {
    for x in [
        i64::MIN,
        i64::from(i32::MIN),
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
        i64::from(i32::MAX),
        i64::MAX,
    ] {
        let values = vec![Value::Int(x), Value::Flag(true), Value::Flag(false)];
        assert!(decode(&uncompressed(&values)) == Some(values.clone()));
        #[cfg(not(feature = "compat"))]
        assert!(decode(&encode(&values)) == Some(values));
    }
    assert_eq!(encode(&[Value::Int(3)]), "AAEAAAAACgEAAAAD");
    for bad in [
        "",
        "AA==",
        "AAEAAAAACgEAAAA",
        "AAEAAAAACgEAAAAD=",
        "AAEAAAAB",
    ] {
        assert!(decode(bad).is_none());
    }
}

#[cfg(not(feature = "compat"))]
#[test]
fn compressed_input() {
    assert!(decode("AXicY2QAAi5GIMEMAABaABA=") == Some(vec![Value::Int(3)]));
}

#[test]
fn compressed_signed_scalar() {
    assert_eq!(
        encode(&[Value::Int(-(1i64 << 59))]),
        "AXicY2QAAi4OBjj4AQAB/gEM"
    );
}

#[test]
fn v1_normalizes_nonzero_bytes() {
    for b in 0..=255 {
        let input = base64(&[0, 1, 0, 0, 0, 1, b]);
        let values = decode(&input).unwrap();
        assert!(values == vec![Value::Flag(b != 0)]);
        assert_eq!(
            uncompressed(&values),
            base64(&[0, 1, 0, 0, 0, 1, aufheben::normalize_flag(b)])
        );
        for forced in [false, true] {
            assert_eq!(
                aufheben::v1_replay_flag(b, true, forced),
                if forced == (b != 0) {
                    Some(forced)
                } else {
                    None
                }
            );
        }
    }
}

#[cfg(not(feature = "compat"))]
#[test]
fn only_the_first_checked_zlib_stream_is_consumed() {
    let mut bytes = unbase64("AXicY2QAAi5GIMEMAABaABA=").unwrap();
    let next = bytes[1..].to_vec();
    bytes.extend_from_slice(&next);
    assert!(decode(&base64(&bytes)) == Some(vec![Value::Int(3)]));
    bytes[next.len()] ^= 1;
    assert!(decode(&base64(&bytes)).is_none());
}
