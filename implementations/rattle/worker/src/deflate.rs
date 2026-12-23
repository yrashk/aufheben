// RFC 1950 wrapper with one RFC 1951 block. For short tapes reproduce
// miniz_oxide 0.8.9 level six (see LICENSE.miniz).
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
}

struct Codes {
    widths: Vec<usize>,
    codes: Vec<usize>,
}

impl Codes {
    fn canonical(widths: Vec<usize>) -> Self {
        let mut codes = vec![0; widths.len()];
        let mut next = 0;
        for length in 1..=15 {
            next *= 2;
            for (index, &n) in widths.iter().enumerate() {
                if n == length {
                    codes[index] = next;
                    next += 1;
                }
            }
        }
        Self { widths, codes }
    }

    // Pick the two lightest nodes. Earlier nodes win ties, including
    // leaves before internal nodes of equal weight.
    fn tree(mut weights: Vec<usize>, minimum: usize, limit: usize) -> Option<Self> {
        while weights.len() > minimum && weights.last() == Some(&0) {
            weights.pop();
        }
        let size = weights.len();
        let mut parent = vec![0; size * 2];
        let mut widths = vec![0; size];
        for i in 0..size {
            if weights[i] != 0 {
                widths[i] = 1;
            }
        }
        loop {
            let mut first = None;
            let mut second = None;
            for (i, &w) in weights.iter().enumerate() {
                if w == 0 {
                    continue;
                }
                if first.map_or(true, |j| w < weights[j]) {
                    second = first;
                    first = Some(i);
                } else if second.map_or(true, |j| w < weights[j]) {
                    second = Some(i);
                }
            }
            let (Some(a), Some(b)) = (first, second) else {
                break;
            };
            parent[a] = weights.len();
            parent[b] = weights.len();
            weights.push(weights[a] + weights[b]);
            weights[a] = 0;
            weights[b] = 0;
        }
        for i in 0..size {
            let mut j = parent[i];
            while j != 0 && parent[j] != 0 {
                widths[i] += 1;
                j = parent[j];
            }
            if widths[i] > limit {
                return None;
            }
        }
        Some(Self::canonical(widths))
    }

    fn emit(&self, out: &mut Bits, symbol: usize) {
        out.code(self.codes[symbol], self.widths[symbol]);
    }
}

// Store each symbol together with the low-order bits that follow it.
type Symbol = (usize, usize, usize);

fn header(out: &mut Bits, lit: &Codes, dist: &Codes) -> Option<()> {
    let mut widths = lit.widths.clone();
    widths.extend_from_slice(&dist.widths);
    let mut runs: Vec<Symbol> = Vec::new();
    let mut i = 0;
    while i < widths.len() {
        let start = i;
        let w = widths[i];
        while i < widths.len() && widths[i] == w {
            i += 1;
        }
        let mut remaining = i - start;
        if w != 0 {
            runs.push((w, 0, 0));
            remaining -= 1;
        }
        while remaining >= 3 {
            let chunk = remaining.min(if w == 0 { 138 } else { 6 });
            runs.push(if w != 0 {
                (16, chunk - 3, 2)
            } else if chunk <= 10 {
                (17, chunk - 3, 3)
            } else {
                (18, chunk - 11, 7)
            });
            remaining -= chunk;
        }
        for _ in 0..remaining {
            runs.push((w, 0, 0));
        }
    }
    let mut counts = vec![0; 19];
    for &(s, _, _) in &runs {
        counts[s] += 1;
    }
    let tree = Codes::tree(counts, 19, 7)?;
    let order = [
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
    ];
    let mut n = order.len();
    while n > 4 && tree.widths[order[n - 1]] == 0 {
        n -= 1;
    }
    out.extra(5, 3);
    out.extra(lit.widths.len() - 257, 5);
    out.extra(dist.widths.len() - 1, 5);
    out.extra(n - 4, 4);
    for &s in &order[..n] {
        out.extra(tree.widths[s], 3);
    }
    for (s, x, bits) in runs {
        tree.emit(out, s);
        out.extra(x, bits);
    }
    Some(())
}

fn key(data: &[u8], i: usize) -> usize {
    ((data[i] as usize) << 10 ^ (data[i + 1] as usize) << 5 ^ data[i + 2] as usize) & 32767
}

fn longest(data: &[u8], start: usize, min: usize) -> (usize, usize) {
    let limit = (data.len() - start).min(258);
    let mut best = (min, 0);
    if limit <= min {
        return best;
    }
    let mut budget = if min >= 32 { 11 } else { 43 };
    let mut batch = 0;
    for from in (1..start).rev() {
        if key(data, from) != key(data, start) {
            continue;
        }
        batch += 1;
        let n = best.0;
        if data[from + n] == data[start + n] && data[from + n - 1] == data[start + n - 1] {
            let length =
                aufheben::match_prefix(&data[from..from + limit], &data[start..start + limit]);
            if length > n {
                best = (length, start - from);
            }
            if length == limit {
                break;
            }
            batch = 3;
        }
        if batch == 3 {
            budget -= 1;
            if budget == 0 {
                break;
            }
            batch = 0;
        }
    }
    best
}

pub fn pack(data: &[u8]) -> Option<Vec<u8>> {
    if data.len() < 9 || data.len() > 300 {
        return None;
    }
    let mut out = Bits {
        bytes: vec![1, 0x78, 0x9c],
        used: 0,
    };
    let mut tokens: Vec<(Symbol, Option<Symbol>)> = Vec::new();
    let mut pos = 0;
    while pos < data.len() {
        let (mut len, mut distance) = longest(data, pos, 2);
        // A lookahead uses the current length as its search threshold.
        // Repeating it with threshold two can select a different distance.
        while distance != 0 && len < 128 {
            let next = longest(data, pos + 1, len);
            if next.1 == 0 {
                break;
            }
            tokens.push(((data[pos] as usize, 0, 0), None));
            pos += 1;
            (len, distance) = next;
        }
        if distance == 0 {
            tokens.push(((data[pos] as usize, 0, 0), None));
            pos += 1;
        } else {
            // Check the proof preconditions at the dialect boundary.
            if len < 3 || len > 258 || distance > 299 {
                return None;
            }
            let (l, (le, lw)) = aufheben::deflate_length(len);
            let (d, (de, dw)) = aufheben::deflate_distance(distance);
            tokens.push(((l, le, lw), Some((d, de, dw))));
            pos += len;
        }
    }
    tokens.push(((256, 0, 0), None));
    let (lit, dist) = if data.len() < 48 {
        out.extra(3, 3);
        let widths = (0..288)
            .map(|i| {
                if i < 144 {
                    8
                } else if i < 256 {
                    9
                } else if i < 280 {
                    7
                } else {
                    8
                }
            })
            .collect();
        (Codes::canonical(widths), Codes::canonical(vec![5; 32]))
    } else {
        let mut a = vec![0; 286];
        let mut b = vec![0; 17];
        for &((s, _, _), d) in &tokens {
            a[s] += 1;
            if let Some((i, _, _)) = d {
                b[i] += 1;
            }
        }
        let lit = Codes::tree(a, 257, 15)?;
        let dist = Codes::tree(b, 1, 15)?;
        header(&mut out, &lit, &dist)?;
        (lit, dist)
    };
    for ((s, x, n), d) in tokens {
        lit.emit(&mut out, s);
        out.extra(x, n);
        if let Some((i, y, k)) = d {
            dist.emit(&mut out, i);
            out.extra(y, k);
        }
    }
    out.bytes
        .extend_from_slice(&aufheben::frame_checksum(data).to_be_bytes());
    if out.bytes.len() <= data.len() {
        Some(out.bytes)
    } else {
        None
    }
}

#[test]
fn branch_block_lazy_match() {
    // Two 57-byte child choices from witnesses/branch-block-before.json.
    let mut raw = vec![1, 0, 0, 0, 5, 2, 0, 0, 0, 0];
    for low in [8, 255] {
        raw.extend_from_slice(&[10, 57, 0, 0, 0, low]);
        raw.extend_from_slice(&[0; 55]);
        raw.push(1);
        if low == 8 {
            raw.push(0);
        }
    }
    let expected = vec![
        1, 120, 156, 157, 203, 177, 9, 0, 0, 8, 196, 192, 188, 32, 136, 27, 185, 255, 96, 42, 184,
        129, 41, 174, 139, 0, 183, 133, 172, 37, 248, 165, 219, 155, 95, 26, 113, 232, 1, 152,
    ];
    assert_eq!(pack(&raw), Some(expected));
}

#[test]
fn verify_all_short_tokens() {
    // Independent RFC base tables for the worker's one-block range.
    const LENGTH: [usize; 29] = [
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115,
        131, 163, 195, 227, 258,
    ];
    const DISTANCE: [usize; 17] = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257,
    ];

    for n in 3..=258 {
        assert!(n >= 3 && n <= 258);
        let i = LENGTH.iter().rposition(|&base| base <= n).unwrap();
        let bits = if i == 28 {
            0
        } else {
            (i / 4).saturating_sub(1)
        };
        assert_eq!(
            aufheben::deflate_length(n),
            (257 + i, (n - LENGTH[i], bits))
        );
    }
    for n in 1..=299 {
        assert!(n >= 1 && n <= 299);
        let i = DISTANCE.iter().rposition(|&base| base <= n).unwrap();
        assert_eq!(
            aufheben::deflate_distance(n),
            (i, (n - DISTANCE[i], (i / 2).saturating_sub(1)))
        );
    }
    assert_eq!(aufheben::frame_checksum(b""), 1);
    assert_eq!(aufheben::frame_checksum(b"Wikipedia"), 0x11e60398);
}

#[test]
fn overlapping_matches() {
    assert_eq!(aufheben::match_prefix(b"", b"abc"), 0);
    assert_eq!(aufheben::match_prefix(b"ab", b"a"), 1);
    assert_eq!(aufheben::match_prefix(b"abc", b"abd"), 2);
    let mut data = vec![42; 300];
    // The overlapping one-byte backreference stops at the RFC limit.
    assert_eq!(longest(&data, 2, 2), (258, 1));
    data[259] = 41;
    assert_eq!(longest(&data, 2, 2), (257, 1));
}
