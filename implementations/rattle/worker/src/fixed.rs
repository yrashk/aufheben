// RFC 1950 wrapper and one final fixed-code RFC 1951 block for tapes
// shorter than miniz's 48-byte dynamic-tree threshold.
struct Bits {
    bytes: Vec<u8>,
    used: u8,
}

impl Bits {
    fn bit(&mut self, value: usize) {
        if self.used == 0 {
            self.bytes.push(0);
        }
        let i = self.bytes.len() - 1;
        self.bytes[i] |= ((value & 1) as u8) << self.used;
        self.used = (self.used + 1) % 8;
    }

    fn code(&mut self, value: usize, count: usize) {
        for bit in (0..count).rev() {
            self.bit(value >> bit);
        }
    }

    fn extra(&mut self, value: usize, count: usize) {
        for bit in 0..count {
            self.bit(value >> bit);
        }
    }

    fn symbol(&mut self, s: usize) {
        if s < 144 {
            self.code(48 + s, 8);
        } else if s < 256 {
            self.code(400 + s - 144, 9);
        } else {
            self.code(s - 256, 7);
        }
    }

    fn copy(&mut self, length: usize, distance: usize) {
        let lengths = [
            3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43,
        ];
        let offsets = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33];
        let mut l = 0usize;
        let mut d = 0usize;
        while l + 1 < lengths.len() && length >= lengths[l + 1] {
            l += 1;
        }
        while d + 1 < offsets.len() && distance >= offsets[d + 1] {
            d += 1;
        }
        self.symbol(257 + l);
        self.extra(length - lengths[l], (l / 4).saturating_sub(1));
        self.code(d, 5);
        self.extra(distance - offsets[d], (d / 2).saturating_sub(1));
    }
}

// Position zero is the chain terminator. Nearest equal matches win.
// For these tapes every predecessor can be inspected.
fn longest(data: &[u8], start: usize) -> (usize, usize) {
    let mut best = (2, 0);
    for from in (1..start).rev() {
        let mut n = 0;
        while start + n < data.len() && data[start + n] == data[from + n] {
            n += 1;
        }
        if n > best.0 {
            best = (n, start - from);
        }
    }
    best
}

pub fn pack(data: &[u8]) -> Option<Vec<u8>> {
    if data.len() < 9 || data.len() >= 48 {
        return None;
    }
    let mut out = Bits {
        bytes: vec![1, 0x78, 0x9c],
        used: 0,
    };
    out.extra(3, 3);
    let mut pos = 0;
    while pos < data.len() {
        let (len, distance) = longest(data, pos);
        if distance == 0 || longest(data, pos + 1).0 > len {
            out.symbol(data[pos] as usize);
            pos += 1;
        } else {
            out.copy(len, distance);
            pos += len;
        }
    }
    out.symbol(256);
    let mut a = 1u32;
    let mut b = 0u32;
    for x in data {
        a = (a + *x as u32) % 65521;
        b = (b + a) % 65521;
    }
    out.bytes.extend_from_slice(&((b << 16) | a).to_be_bytes());
    if out.bytes.len() <= data.len() {
        Some(out.bytes)
    } else {
        None
    }
}
