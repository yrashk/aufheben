module hegel

import hash.adler32
import math
import math.bits

// Single-block V1 writer, adapted from Aufheben's Go port following
// miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951. Restrict match lengths
// and distances to those reachable within a 147-byte tape (10 bytes of headers and
// up to 137 signed bytes for a 1088-bit magnitude).
const length_bases = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
	67, 83, 99, 115, 131, 163]
const distance_bases = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129]
const code_order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

struct BlockToken {
	symbol int
	value  int
	extra  int
}

struct HuffNode {
	weight int
	serial int
	leaves []int
}

fn (a HuffNode) < (b HuffNode) bool {
	return a.weight < b.weight || (a.weight == b.weight && a.serial < b.serial)
}

// Merge equal weights in symbol order, followed by creation order.
fn block_widths(symbols []int, minimum int) []int {
	mut n := minimum
	for x in symbols { n = math.max(n, x + 1) }
	mut counts := []int{len: n}
	for x in symbols { counts[x]++ }
	mut q := []HuffNode{}
	for i, weight in counts {
		if weight != 0 { q << HuffNode{weight, i, [i]} }
	}
	mut sizes := []int{len: n}
	if q.len == 1 { sizes[q[0].serial] = 1 }
	for serial := n; q.len > 1; serial++ {
		q.sort(a < b)
		mut leaves := q[0].leaves.clone()
		leaves << q[1].leaves
		for i in leaves { sizes[i]++ }
		q[1] = HuffNode{q[0].weight + q[1].weight, serial, leaves}
		q.delete(0)
	}
	return sizes
}

fn block_codes(widths []int) []int {
	mut codes := []int{len: widths.len}
	mut next := 0
	for width in 1 .. 16 {
		next <<= 1
		for i, n in widths {
			if n == width {
				codes[i] = int(bits.reverse_16(u16(next)) >> (16 - width))
				next++
			}
		}
	}
	return codes
}

fn block_runs(widths []int) []BlockToken {
	mut packed := []BlockToken{}
	mut i := 0
	for i < widths.len {
		width, start := widths[i], i
		for i < widths.len && widths[i] == width { i++ }
		mut n := i - start
		if width > 0 {
			packed << BlockToken{width, 0, 0}
			n--
		}
		for n >= 3 {
			k := math.min(n, if width == 0 { 138 } else { 6 })
			if width != 0 {
				packed << BlockToken{16, k - 3, 2}
			} else if k <= 10 {
				packed << BlockToken{17, k - 3, 3}
			} else {
				packed << BlockToken{18, k - 11, 7}
			}
			n -= k
		}
		for _ in 0 .. n { packed << BlockToken{width, 0, 0} }
	}
	return packed
}

struct BitWriter {
mut:
	data    []u8 = [u8(0x78), 0x9c]
	pending int
	count   int
}

fn (mut w BitWriter) emit(x int, width int) {
	w.pending |= x << w.count
	w.count += width
	for w.count >= 8 {
		w.data << u8(w.pending)
		w.pending >>= 8
		w.count -= 8
	}
}

fn block_match(data []u8, i int) (int, int) {
	mut length, mut distance := 2, 0
	// Zero is the writer's empty dictionary entry.
	for j := i - 1; j > 0; j-- {
		mut k := 0
		for i + k < data.len && data[i + k] == data[j + k] { k++ }
		if k > length {
			length, distance = k, i - j
		}
	}
	return length, distance
}

fn block_slot(bases []int, x int) int {
	mut i := bases.len - 1
	for i > 0 && x < bases[i] { i-- }
	return i
}

// Emit the alphabet used by a dynamic block. Fall back to the regular
// compressor if a code-length code would exceed the three-bit field.
fn (mut w BitWriter) dynamic_header(lit []int, dist []int) bool {
	mut widths := lit.clone()
	widths << dist
	packed := block_runs(widths)
	sizes := block_widths(packed.map(it.symbol), 19)
	if sizes.any(it > 7) { return false }
	table := block_codes(sizes)
	mut n := 4
	for i, symbol in code_order {
		if sizes[symbol] > 0 { n = math.max(n, i + 1) }
	}
	w.emit(5, 3)
	w.emit(lit.len - 257, 5)
	w.emit(dist.len - 1, 5)
	w.emit(n - 4, 4)
	for symbol in code_order[..n] { w.emit(sizes[symbol], 3) }
	for t in packed {
		w.emit(table[t.symbol], sizes[t.symbol])
		w.emit(t.value, t.extra)
	}
	return true
}

fn short_deflate(data []u8) ?[]u8 {
	if data.len > 147 { return none }
	mut w := BitWriter{}
	mut items := []BlockToken{}
	mut i := 0
	for i < data.len {
		n, d := block_match(data, i)
		next, _ := block_match(data, i + 1)
		if d == 0 || next > n {
			items << BlockToken{int(data[i]), 0, 0}
			i++
		} else {
			items << BlockToken{257 + block_slot(length_bases, n), n, d}
			i += n
		}
	}
	items << BlockToken{256, 0, 0}
	mut lit := []int{}
	mut dist := []int{}
	if data.len < 48 {
		w.emit(3, 3)
		for j in 0 .. 288 {
			lit << if j >= 144 && j < 256 {
				9
			} else if j >= 256 && j < 280 {
				7
			} else {
				8
			}
		}
		dist = []int{len: 32, init: 5}
	} else {
		lit = block_widths(items.map(it.symbol), 257)
		dist = block_widths(items.filter(it.extra > 0).map(block_slot(distance_bases, it.extra)), 1)
		if !w.dynamic_header(lit, dist) { return none }
	}
	literals, offsets := block_codes(lit), block_codes(dist)
	for t in items {
		w.emit(literals[t.symbol], lit[t.symbol])
		if t.extra != 0 {
			k := t.symbol - 257
			w.emit(t.value - length_bases[k], math.max(0, k / 4 - 1))
			j := block_slot(distance_bases, t.extra)
			w.emit(offsets[j], dist[j])
			w.emit(t.extra - distance_bases[j], math.max(0, j / 2 - 1))
		}
	}
	if w.count > 0 { w.data << u8(w.pending) }
	checksum := adler32.checksum(data)
	for shift in [24, 16, 8, 0] { w.data << u8(checksum >> shift) }
	return w.data
}
