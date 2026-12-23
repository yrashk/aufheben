package hegel

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"io"
	"math"
	"math/big"
	"slices"
	"unicode/utf8"
)

var errInvalidArg = errors.New("invalid reproduction blob")

func rawFloat(x any) (float64, bool) {
	if v, ok := x.(float64); ok {
		return v, true
	}
	if tag, ok := x.([]any); ok && len(tag) == 2 && tag[0] == "float" {
		bits, ok := tag[1].(uint64)
		return math.Float64frombits(bits), ok
	}
	return 0, false
}
func rawBytes(x any) ([]byte, bool) {
	tag, ok := x.([]string)
	if !ok || len(tag) != 2 || tag[0] != "bytes" {
		return nil, false
	}
	data, e := base64.StdEncoding.DecodeString(tag[1])
	return data, e == nil
}
func asBig(x any) *big.Int {
	switch v := x.(type) {
	case int64:
		return big.NewInt(v)
	case uint64:
		return new(big.Int).SetUint64(v)
	default:
		return x.(*big.Int)
	}
}
func appendRecords(b []byte, tape []any) ([]byte, error) {
	b = binary.LittleEndian.AppendUint32(b, uint32(len(tape)))
	for _, item := range tape {
		switch x := item.(type) {
		case cloneRecord:
			var err error
			b, err = appendRecords(append(b, 5), x.children)
			if err != nil {
				return nil, err
			}
		case bool:
			b = append(b, 1, 0)
			if x {
				b[len(b)-1] = 1
			}
		case int64, uint64, *big.Int:
			integer := asBig(x)
			m := new(big.Int).Set(integer)
			if integer.Sign() < 0 {
				m.Not(integer)
			}
			n := m.BitLen()/8 + 1
			b = binary.LittleEndian.AppendUint32(append(b, 0, 10), uint32(n))
			data := m.FillBytes(make([]byte, n))
			slices.Reverse(data)
			if integer.Sign() < 0 {
				for i := range data {
					data[i] = ^data[i]
				}
			}
			b = append(b, data...)
		case float64, []any:
			v, ok := rawFloat(x)
			if !ok {
				return nil, errInvalidArg
			}
			b = binary.LittleEndian.AppendUint64(append(b, 2), math.Float64bits(v))
		case []string:
			data, ok := rawBytes(x)
			if !ok {
				return nil, errInvalidArg
			}
			b = binary.LittleEndian.AppendUint32(append(b, 3), uint32(len(data)))
			b = append(b, data...)
		case rawText:
			if len(x)%4 != 0 {
				return nil, errInvalidArg
			}
			b = binary.LittleEndian.AppendUint32(append(b, 4), uint32(len(x)/4))
			b = append(b, x...)
		case string:
			if !utf8.ValidString(x) {
				return nil, errInvalidArg
			}
			b = binary.LittleEndian.AppendUint32(append(b, 4), uint32(utf8.RuneCountInString(x)))
			for _, c := range x {
				b = binary.LittleEndian.AppendUint32(b, uint32(c))
			}
		default:
			return nil, errInvalidArg
		}
	}
	return b, nil
}
func blob(tape []any) (string, error) {
	b, err := appendRecords([]byte{0}, tape)
	if err != nil {
		return "", err
	}
	if len(b)-1 <= 64<<20 {
		var packed []byte
		if len(b)-1 <= 8192 {
			packed = shortDeflate(b[1:])
		}
		if packed == nil {
			var buf bytes.Buffer
			w := zlib.NewWriter(&buf)
			if _, err := w.Write(b[1:]); err != nil {
				return "", err
			}
			if err := w.Close(); err != nil {
				return "", err
			}
			packed = buf.Bytes()
		}
		if len(packed) < len(b)-1 {
			b = append([]byte{1}, packed...)
		}
	}
	return base64.StdEncoding.EncodeToString(b), nil
}
func choices(encoded string) ([]any, error) {
	b, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if err == nil && len(b) > 1 && b[0] == 1 {
		input := bytes.NewReader(b[1:])
		z, e := zlib.NewReader(input)
		if e != nil {
			return nil, errInvalidArg
		}
		body, e := io.ReadAll(io.LimitReader(z, (64<<20)+1))
		if z.Close() != nil || e != nil || len(body) > 64<<20 {
			return nil, errInvalidArg
		}
		b = append([]byte{0}, body...)
	}
	if err != nil || len(b) < 5 || b[0] != 0 {
		return nil, errInvalidArg
	}
	tape, _, err := readRecords(b[1:], 0)
	return tape, err
}

type cloneRecord struct{ children []any }

// V1 permits arbitrary u32 words in an unused text choice. Keep any
// non-scalar record distinct from both a drawable string and binary data.
type rawText []byte

func readRecords(b []byte, depth int) ([]any, []byte, error) {
	if depth > 100 || len(b) < 4 {
		return nil, nil, errInvalidArg
	}
	count := binary.LittleEndian.Uint32(b)
	b = b[4:]
	var tape []any
	for range count {
		if len(b) < 2 {
			return nil, nil, errInvalidArg
		}
		tag := b[0]
		b = b[1:]
		switch tag {
		case 5:
			children, rest, err := readRecords(b, depth+1)
			if err != nil {
				return nil, nil, err
			}
			tape = append(tape, cloneRecord{children})
			b = rest
		case 1:
			tape = append(tape, b[0] != 0)
			b = b[1:]
		case 2:
			if len(b) < 8 {
				return nil, nil, errInvalidArg
			}
			tape = append(tape, floatTag(math.Float64frombits(binary.LittleEndian.Uint64(b))))
			b = b[8:]
		case 0, 3, 4:
			sub := byte(10)
			if tag == 0 {
				sub, b = b[0], b[1:]
				if sub > 10 {
					return nil, nil, errInvalidArg
				}
			}
			var n int
			if sub < 10 {
				n = 1 << (sub % 5)
			} else {
				if len(b) < 4 {
					return nil, nil, errInvalidArg
				}
				n = int(binary.LittleEndian.Uint32(b))
				b = b[4:]
			}
			if n < 0 || n > len(b) {
				return nil, nil, errInvalidArg
			}
			switch tag {
			case 0:
				data := b[:n]
				neg := n > 0 && (sub < 5 || sub == 10) && data[n-1] >= 128
				slices.Reverse(data)
				if neg {
					for i := range data {
						data[i] = ^data[i]
					}
				}
				v := new(big.Int).SetBytes(data)
				if neg {
					v.Not(v)
				}
				if v.IsInt64() {
					tape = append(tape, v.Int64())
				} else if v.IsUint64() {
					tape = append(tape, v.Uint64())
				} else {
					tape = append(tape, v)
				}
			case 3:
				tape = append(tape, []string{"bytes", base64.StdEncoding.EncodeToString(b[:n])})
			case 4:
				if n > len(b)/4 {
					return nil, nil, errInvalidArg
				}
				var text bytes.Buffer
				valid := true
				for i := range n {
					c := rune(binary.LittleEndian.Uint32(b[4*i:]))
					if !utf8.ValidRune(c) {
						valid = false
						break
					}
					text.WriteRune(c)
				}
				n *= 4
				if valid {
					tape = append(tape, text.String())
				} else {
					tape = append(tape, rawText(b[:n]))
				}
			}
			b = b[n:]
		default:
			return nil, nil, errInvalidArg
		}
	}
	return tape, b, nil
}
