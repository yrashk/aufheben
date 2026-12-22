use base64::{Engine, engine::general_purpose::STANDARD};
use miniz_oxide::{
    DataFormat, MZFlush, MZStatus,
    deflate::compress_to_vec_zlib,
    inflate::stream::{InflateState, inflate},
};
use std::io::{Cursor, Read};

#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Value {
    Flag(bool),
    Number(i128),
}

const LIMIT: usize = 16 << 20;

pub(crate) fn encode(values: &[Value]) -> String {
    let mut raw = (values.len() as u32).to_le_bytes().to_vec();
    for value in values {
        match *value {
            Value::Flag(b) => raw.extend([1, u8::from(b)]),
            Value::Number(n) => {
                let magnitude = if n < 0 { !n } else { n };
                let len = (128 - magnitude.leading_zeros()) / 8 + 1;
                raw.extend([0, 10]);
                raw.extend(len.to_le_bytes());
                raw.extend(&n.to_le_bytes()[..len as usize]);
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
            MZStatus::StreamEnd => return (pos == input.len()).then_some(output),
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
            [1, b] if b < 2 => Value::Flag(b == 1),
            [0, 10] => {
                let n = u32::from_le_bytes(read(&mut src)?) as usize;
                if !(1..=16).contains(&n) {
                    return None;
                }
                let mut bytes = [0; 16];
                src.read_exact(&mut bytes[..n]).ok()?;
                if n > 1
                    && ((bytes[n - 1] == 0 && bytes[n - 2] < 128)
                        || (bytes[n - 1] == 255 && bytes[n - 2] >= 128))
                {
                    return None;
                }
                if bytes[n - 1] >= 128 {
                    bytes[n..].fill(255)
                }
                Value::Number(i128::from_le_bytes(bytes))
            }
            _ => return None,
        });
    }
    (src.position() == raw.len() as u64).then_some(tape)
}
