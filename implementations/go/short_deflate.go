package hegel

import (
	"encoding/binary"
	"hash/adler32"
	"math/bits"
)

// Short tapes use one RFC 1951 fixed block. Go's general-purpose compressor
// adds an empty final block, which changes the choice of envelope.
func shortDeflate(data []byte) []byte {
	if len(data) > 64 {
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
	code := func(n, width int) { emit(int(bits.Reverse16(uint16(n))>>(16-width)), width) }
	match := func(i int) (length, distance int) {
		length = 2
		for j := i - 1; j > 0; j-- {
			k := 0
			for i+k < len(data) && data[i+k] == data[j+k] {
				k++
			}
			if k > length {
				length, distance = k, i-j
			}
		}
		return
	}
	slot := func(value int, bases []int, group, offset, width int) {
		index := len(bases) - 1
		for bases[index] > value {
			index--
		}
		code(index+offset, width)
		emit(value-bases[index], max(0, index/group-1))
	}
	emit(3, 3)
	for i := 0; i < len(data); {
		length, distance := match(i)
		next, _ := match(i + 1)
		if distance == 0 || (length < 16 && next > length) {
			n := int(data[i])
			if n < 144 {
				code(48+n, 8)
			} else {
				code(256+n, 9)
			}
			i++
		} else {
			slot(length, []int{3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59}, 4, 1, 7)
			slot(distance, []int{1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49}, 2, 0, 5)
			i += length
		}
	}
	code(0, 7)
	if count > 0 {
		out = append(out, byte(pending))
	}
	return binary.BigEndian.AppendUint32(out, adler32.Checksum(data))
}
