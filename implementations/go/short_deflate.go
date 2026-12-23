package hegel

import (
	"encoding/binary"
	"hash/adler32"
	"math/bits"
	"slices"
	"sort"
)

// Single-block V1 tapes follow miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
type blockItem struct{ symbol, value, extra int }

func blockWidths(symbols []int, minimum, limit int) []int {
	for _, v := range symbols {
		minimum = max(minimum, v+1)
	}
	counts := make([]int, minimum)
	for _, v := range symbols {
		counts[v]++
	}
	sizes := make([]int, minimum)
	type node struct {
		weight, serial int
		leaves         []int
	}
	var q []node
	for i, w := range counts {
		if w != 0 {
			q = append(q, node{w, i, []int{i}})
		}
	}
	if len(q) == 1 {
		sizes[q[0].serial] = 1
	}
	// With equal weights, merge in symbol order, then creation order.
	for serial := minimum; len(q) > 1; serial++ {
		sort.Slice(q, func(i, j int) bool {
			if q[i].weight == q[j].weight {
				return q[i].serial < q[j].serial
			}
			return q[i].weight < q[j].weight
		})
		leaves := append(q[0].leaves, q[1].leaves...)
		for _, i := range leaves {
			sizes[i]++
		}
		q[1] = node{q[0].weight + q[1].weight, serial, leaves}
		q = q[1:]
	}
	if slices.Max(sizes) > limit {
		// Each split plus removal frees one slot at the deepest level.
		bins := make([]int, limit+1)
		occupied := 0
		var ranked []int
		for i, w := range sizes {
			if w == 0 {
				continue
			}
			k := min(w, limit)
			bins[k]++
			occupied += 1 << (limit - k)
			ranked = append(ranked, i)
		}
		for ; occupied > 1<<limit; occupied-- {
			bins[limit]--
			k := limit - 1
			for bins[k] == 0 {
				k--
			}
			bins[k]--
			bins[k+1] += 2
		}
		sort.SliceStable(ranked, func(i, j int) bool { return counts[ranked[i]] < counts[ranked[j]] })
		w := limit
		for _, i := range ranked {
			for bins[w] == 0 {
				w--
			}
			sizes[i] = w
			bins[w]--
		}
	}
	return sizes
}

func blockCodes(sizes []int) []int {
	codes := make([]int, len(sizes))
	next := 0
	for width := 1; width <= slices.Max(sizes); width++ {
		next <<= 1
		for i, w := range sizes {
			if w == width {
				codes[i] = int(bits.Reverse16(uint16(next)) >> (16 - w))
				next++
			}
		}
	}
	return codes
}

func blockRuns(sizes []int) []blockItem {
	var packed []blockItem
	for i := 0; i < len(sizes); {
		w, start := sizes[i], i
		for i < len(sizes) && sizes[i] == w {
			i++
		}
		n := i - start
		if w > 0 {
			packed = append(packed, blockItem{w, 0, 0})
			n--
		}
		for n >= 3 {
			k := min(n, 138)
			switch {
			case w != 0:
				k = min(k, 6)
				packed = append(packed, blockItem{16, k - 3, 2})
			case k <= 10:
				packed = append(packed, blockItem{17, k - 3, 3})
			default:
				packed = append(packed, blockItem{18, k - 11, 7})
			}
			n -= k
		}
		for range n {
			packed = append(packed, blockItem{w, 0, 0})
		}
	}
	return packed
}

func shortDeflate(data []byte) []byte {
	if len(data) > 8192 {
		panic("short deflate limit")
	}
	out := []byte{0x78, 0x9c}
	var pending, count int
	emit := func(x, width int) {
		pending |= x << count
		count += width
		for count >= 8 {
			out = append(out, byte(pending))
			pending >>= 8
			count -= 8
		}
	}
	// miniz_oxide level 6 probes three candidates at a time. Once a
	// candidate passes the two-byte suffix filter it uses up the group.
	heads := make(map[int]int)
	prior := make([]int, len(data))
	for i := 1; i+2 < len(data); i++ {
		key := (int(data[i])<<10 ^ int(data[i+1])<<5 ^ int(data[i+2])) & 32767
		prior[i], heads[key] = heads[key], i
	}
	match := func(i, length int) (int, int) {
		limit := min(258, len(data)-i)
		distance, j := 0, i
		budget := 43
		if length >= 32 {
			budget = 11
		}
		for ; budget > 0 && length < limit; budget-- {
			for k := 0; k < 3; k++ {
				j = prior[j]
				if j == 0 {
					return length, distance
				}
				if data[i+length-1] != data[j+length-1] || data[i+length] != data[j+length] {
					continue
				}
				n := 0
				for n < limit && data[i+n] == data[j+n] {
					n++
				}
				if n > length {
					length, distance = n, i-j
				}
				break
			}
		}
		return length, distance
	}
	lengths := []int{3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258}
	distances := []int{1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145}
	slot := func(table []int, n int) int { return sort.SearchInts(table, n+1) - 1 }
	var items []blockItem
	for i := 0; i < len(data); {
		n, d := match(i, 2)
		for d != 0 && n < 128 {
			longer, offset := match(i+1, n)
			if offset == 0 {
				break
			}
			items = append(items, blockItem{int(data[i]), 0, 0})
			i++
			n, d = longer, offset
		}
		if d == 0 {
			items = append(items, blockItem{int(data[i]), 0, 0})
			i++
		} else {
			items = append(items, blockItem{257 + slot(lengths, n), n, d})
			i += n
		}
	}
	items = append(items, blockItem{256, 0, 0})
	var lit, dist []int
	if len(data) < 48 {
		emit(3, 3)
		for i := range 288 {
			w := 8
			if i >= 144 && i < 256 {
				w = 9
			} else if i >= 256 && i < 280 {
				w = 7
			}
			lit = append(lit, w)
		}
		for range 32 {
			dist = append(dist, 5)
		}
	} else {
		var symbols, offsets []int
		for _, t := range items {
			symbols = append(symbols, t.symbol)
			if t.extra > 0 {
				offsets = append(offsets, slot(distances, t.extra))
			}
		}
		lit = blockWidths(symbols, 257, 15)
		dist = blockWidths(offsets, 1, 15)
		packed := blockRuns(slices.Concat(lit, dist))
		symbols = nil
		for _, t := range packed {
			symbols = append(symbols, t.symbol)
		}
		sizes := blockWidths(symbols, 19, 7)
		table := blockCodes(sizes)
		order := []int{16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15}
		n := 4
		for i, v := range order {
			if sizes[v] != 0 {
				n = max(n, i+1)
			}
		}
		emit(5, 3)
		emit(len(lit)-257, 5)
		emit(len(dist)-1, 5)
		emit(n-4, 4)
		for _, v := range order[:n] {
			emit(sizes[v], 3)
		}
		for _, t := range packed {
			emit(table[t.symbol], sizes[t.symbol])
			emit(t.value, t.extra)
		}
	}
	literals := blockCodes(lit)
	offsets := blockCodes(dist)
	for _, t := range items {
		emit(literals[t.symbol], lit[t.symbol])
		if t.extra != 0 {
			j := t.symbol - 257
			if j != 28 {
				emit(t.value-lengths[j], max(0, j/4-1))
			}
			j = slot(distances, t.extra)
			emit(offsets[j], dist[j])
			emit(t.extra-distances[j], max(0, j/2-1))
		}
	}
	if count > 0 {
		out = append(out, byte(pending))
	}
	return binary.BigEndian.AppendUint32(out, adler32.Checksum(data))
}
