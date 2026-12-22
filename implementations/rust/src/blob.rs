use base64::{Engine, engine::general_purpose::STANDARD};
use dashu_int::{IBig, UBig};
use miniz_oxide::{
    DataFormat, MZFlush, MZStatus,
    deflate::compress_to_vec_zlib,
    inflate::stream::{InflateState, inflate},
};
use std::io::{Cursor, Read};

#[derive(Clone, Debug, PartialEq)]
pub(crate) enum Value {
    Flag(bool),
    Number(IBig),
}

const LIMIT: usize = 16 << 20;

pub(crate) fn encode(values: &[Value]) -> String {
    let mut raw = (values.len() as u32).to_le_bytes().to_vec();
    for value in values {
        match value {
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
    let count = u32::from_le_bytes(read(&mut src)?);
    let mut tape = Vec::new();
    for _ in 0..count {
        tape.push(match read(&mut src)? {
            [1, b] => Value::Flag(b != 0),
            [0, sub @ 0..=10] => {
                let n = if sub == 10 {
                    u32::from_le_bytes(read(&mut src)?) as usize
                } else {
                    1 << (sub % 5)
                };
                let start = src.position() as usize;
                let end = start.checked_add(n)?;
                let bytes = raw.get(start..end)?;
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
