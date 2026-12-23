module hegel

import hash.adler32
import math
import math.bits

// Single-block V1 writer, adapted from Aufheben's Go port following
// miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
const length_bases = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
	67, 83, 99, 115, 131, 163, 195, 227, 258]
const distance_bases = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145]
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
fn block_widths(symbols []int, minimum int, limit int) []int {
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
	if sizes.any(it > limit) {
		// Count slots after clamping. A split plus removal frees one
		// slot at maximum depth while keeping all the leaves.
		mut bins := []int{len: limit + 1}
		mut occupied := 0
		mut ranked := []HuffNode{}
		for i, w in sizes {
			if w == 0 { continue }
			k := math.min(limit, w)
			bins[k]++
			occupied += 1 << (limit - k)
			ranked << HuffNode{weight: counts[i], serial: i}
		}
		for occupied > (1 << limit) {
			bins[limit]--
			mut k := limit - 1
			for bins[k] == 0 { k-- }
			bins[k]--
			bins[k + 1] += 2
			occupied--
		}
		// Reuse the same tie order, assigning longest codes first.
		ranked.sort(a < b)
		mut w := limit
		for leaf in ranked {
			for bins[w] == 0 { w-- }
			sizes[leaf.serial] = w
			bins[w]--
		}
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

// miniz_oxide level six spends one probe on up to three entries
// of the same hash chain. A suffix hit ends the group early.
fn block_match(data []u8, prior []int, i int, initial int) (int, int) {
	limit := math.min(258, data.len - i)
	mut length, mut distance := initial, 0
	mut j := i
	budget := if initial < 32 { 43 } else { 11 }
	for _ in 0 .. budget {
		if length >= limit { break }
		for _ in 0 .. 3 {
			j = prior[j]
			if j == 0 { return length, distance }
			if data[i + length - 1] != data[j + length - 1] || data[i + length] != data[j + length] {
				continue
			}
			mut n := 0
			for n < limit && data[i + n] == data[j + n] { n++ }
			if n > length { length, distance = n, i - j }
			break
		}
	}
	return length, distance
}

fn block_slot(bases []int, x int) int {
	mut i := bases.len - 1
	for i > 0 && x < bases[i] { i-- }
	return i
}

// Header widths fit a three-bit field.
fn (mut w BitWriter) dynamic_header(lit []int, dist []int) {
	mut widths := lit.clone()
	widths << dist
	packed := block_runs(widths)
	sizes := block_widths(packed.map(it.symbol), 19, 7)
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
}

fn short_deflate(data []u8) ?[]u8 {
	if data.len > 8192 { return none }
	mut w := BitWriter{}
	mut items := []BlockToken{}
	mut heads := map[int]int{}
	mut prior := []int{len: data.len}
	for i := 1; i + 2 < data.len; i++ {
		key := (int(data[i]) << 10 ^ int(data[i + 1]) << 5 ^ int(data[i + 2])) & 32767
		prior[i] = heads[key]
		heads[key] = i
	}
	mut i := 0
	for i < data.len {
		mut n, mut d := block_match(data, prior, i, 2)
		for d != 0 && n < 128 {
			longer, offset := block_match(data, prior, i + 1, n)
			if offset == 0 { break }
			items << BlockToken{int(data[i]), 0, 0}
			i++
			n, d = longer, offset
		}
		if d == 0 {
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
		lit = block_widths(items.map(it.symbol), 257, 15)
		dist = block_widths(items.filter(it.extra > 0).map(block_slot(distance_bases, it.extra)), 1, 15)
		w.dynamic_header(lit, dist)
	}
	literals, offsets := block_codes(lit), block_codes(dist)
	for t in items {
		w.emit(literals[t.symbol], lit[t.symbol])
		if t.extra != 0 {
			k := t.symbol - 257
			if k != 28 { w.emit(t.value - length_bases[k], math.max(0, k / 4 - 1)) }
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
