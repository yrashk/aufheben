use base64::{Engine, engine::general_purpose::STANDARD};
use dashu_int::{IBig, UBig};
use miniz_oxide::{
    DataFormat, MZFlush, MZStatus,
    deflate::compress_to_vec_zlib,
    inflate::stream::{InflateState, inflate},
};
use std::io::{Cursor, Read};

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Value {
    Float(u64),
    Bytes(Vec<u8>),
    Text(String),
    // Structurally complete, but cannot satisfy a native string draw.
    NonScalarText(Vec<u8>),
    Flag(bool),
    Number(IBig),
    Clone(Vec<Value>),
}

const LIMIT: usize = 16 << 20;

pub(crate) fn encode(values: &[Value]) -> String {
    fn records(values: &[Value], raw: &mut Vec<u8>) {
        raw.extend((values.len() as u32).to_le_bytes());
        for value in values {
            match value {
                Value::Float(bits) => {
                    raw.push(2);
                    raw.extend(bits.to_le_bytes());
                }
                Value::Bytes(v) => {
                    raw.push(3);
                    raw.extend((v.len() as u32).to_le_bytes());
                    raw.extend(v)
                }
                Value::NonScalarText(words) => {
                    raw.push(4);
                    raw.extend(((words.len() / 4) as u32).to_le_bytes());
                    raw.extend(words)
                }
                Value::Text(v) => {
                    raw.push(4);
                    raw.extend((v.chars().count() as u32).to_le_bytes());
                    for c in v.chars() {
                        raw.extend((c as u32).to_le_bytes())
                    }
                }
                Value::Clone(children) => {
                    raw.push(5);
                    records(children, raw);
                }
                Value::Flag(b) => raw.extend([1, u8::from(*b)]),
                Value::Number(n) => {
                    let bytes = n.to_le_bytes();
                    // Dashu returns no bytes for zero. Hegel writes one zero byte.
                    let bytes: &[u8] = if bytes.is_empty() { &[0] } else { &bytes };
                    raw.extend([0, 10]);
                    raw.extend((bytes.len() as u32).to_le_bytes());
                    raw.extend_from_slice(bytes);
                }
            }
        }
    }
    let mut raw = Vec::new();
    records(values, &mut raw);
    let packed = compress_to_vec_zlib(&raw, 6);
    let (flag, body) = if packed.len() < raw.len() {
        (1, packed)
    } else {
        (0, raw)
    };
    STANDARD.encode([&[flag][..], body.as_slice()].concat())
}

fn unpack(input: &[u8]) -> Option<Vec<u8>> {
    let mut output = Vec::new();
    let mut state = InflateState::new_boxed(DataFormat::Zlib);
    let mut pos = 0;
    loop {
        let mut buf = [0; 8192];
        let status = inflate(&mut state, &input[pos..], &mut buf, MZFlush::None);
        pos += status.bytes_consumed;
        if output.len() + status.bytes_written > LIMIT {
            return None;
        }
        output.extend(&buf[..status.bytes_written]);
        match status.status.ok()? {
            MZStatus::StreamEnd => return Some(output),
            _ if status.bytes_written + status.bytes_consumed == 0 => return None,
            _ => {}
        }
    }
}

pub(crate) fn decode(blob: &str) -> Option<Vec<Value>> {
    let data = STANDARD.decode(blob).ok()?;
    let (flag, input) = data.split_first()?;
    let raw = match *flag {
        0 if input.len() <= LIMIT => input.to_vec(),
        1 => unpack(input)?,
        _ => return None,
    };
    let mut src = Cursor::new(raw.as_slice());
    fn read<const N: usize>(src: &mut Cursor<&[u8]>) -> Option<[u8; N]> {
        let mut buf = [0; N];
        src.read_exact(&mut buf).ok()?;
        Some(buf)
    }
    fn records(src: &mut Cursor<&[u8]>, depth: usize) -> Option<Vec<Value>> {
        if depth > 100 {
            return None;
        }
        let count = u32::from_le_bytes(read(src)?);
        let mut tape = Vec::new();
        for _ in 0..count {
            tape.push(match read(src)? {
                [2, _] => {
                    src.set_position(src.position() - 1);
                    Value::Float(u64::from_le_bytes(read(src)?))
                }
                [tag @ (3 | 4), _] => {
                    src.set_position(src.position() - 1);
                    let n = u32::from_le_bytes(read(src)?) as usize;
                    if tag == 3 {
                        let pos = src.position() as usize;
                        let end = pos.checked_add(n)?;
                        let v = src.get_ref().get(pos..end)?.to_vec();
                        src.set_position(end as u64);
                        Value::Bytes(v)
                    } else {
                        let pos = src.position() as usize;
                        let end = pos.checked_add(n.checked_mul(4)?)?;
                        let bytes = src.get_ref().get(pos..end)?;
                        src.set_position(end as u64);
                        let text = bytes.chunks_exact(4).map(|chunk| {
                            char::from_u32(u32::from_le_bytes(chunk.try_into().unwrap()))
                        }).collect::<Option<String>>();
                        match text {
                            Some(v) => Value::Text(v),
                            None => Value::NonScalarText(bytes.to_vec()),
                        }
                    }
                }
                [5, _] => {
                    src.set_position(src.position() - 1);
                    Value::Clone(records(src, depth + 1)?)
                }
                [1, b] => Value::Flag(b != 0),
                [0, sub @ 0..=10] => {
                    let n = if sub == 10 {
                        u32::from_le_bytes(read(src)?) as usize
                    } else {
                        1 << (sub % 5)
                    };
                    let start = src.position() as usize;
                    let end = start.checked_add(n)?;
                    let bytes = src.get_ref().get(start..end)?;
                    src.set_position(end as u64);
                    Value::Number(if (5..10).contains(&sub) {
                        IBig::from(UBig::from_le_bytes(bytes))
                    } else {
                        IBig::from_le_bytes(bytes)
                    })
                }
                _ => return None,
            });
        }
        Some(tape)
    }
    records(&mut src, 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zero_reads_empty_but_writes_one_byte() {
        let zero = decode("AAEAAAAACgAAAAA=").unwrap();
        assert_eq!(zero, [Value::Number(IBig::from(0))]);
        assert_eq!(encode(&zero), "AAEAAAAACgEAAAAA");
    }
}

#[test]
fn sized_fields_round_trip() {
    let xs = [Value::Bytes(vec![0, 255, 128]), Value::Text("🙂\0a".into())];
    assert_eq!(decode(&encode(&xs)).unwrap(), xs);
    let mut raw = vec![0, 1, 0, 0, 0, 4, 1, 0, 0, 0];
    raw.extend(0xd800u32.to_le_bytes());
    let tape = decode(&STANDARD.encode(&raw)).unwrap();
    assert!(matches!(&tape[..], [Value::NonScalarText(_)]));
    assert_eq!(encode(&tape), STANDARD.encode(&raw));
    raw.pop();
    assert_eq!(decode(&STANDARD.encode(raw)), None);
}
