package hegel

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"io"
	"math/bits"
)

var errInvalidArg = errors.New("invalid reproduction blob")

func blob(tape []any) (string, error) {
	b := binary.LittleEndian.AppendUint32([]byte{0}, uint32(len(tape)))
	for _, item := range tape {
		switch x := item.(type) {
		case bool:
			b = append(b, 1, 0)
			if x {
				b[len(b)-1] = 1
			}
		case int64:
			m := x
			if m < 0 {
				m = ^m
			}
			n := bits.Len64(uint64(m))/8 + 1
			b = binary.LittleEndian.AppendUint32(append(b, 0, 10), uint32(n))
			for i := range n {
				b = append(b, byte(x>>(8*i)))
			}
		default:
			return "", errInvalidArg
		}
	}
	if len(b)-1 <= 64<<20 {
		var packed []byte
		if len(b)-1 <= 64 {
			packed = shortDeflate(b[1:])
		} else {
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
		if z.Close() != nil || e != nil || len(body) > 64<<20 || input.Len() != 0 {
			return nil, errInvalidArg
		}
		b = append([]byte{0}, body...)
	}
	if err != nil || len(b) < 5 || b[0] != 0 {
		return nil, errInvalidArg
	}
	count := binary.LittleEndian.Uint32(b[1:])
	b = b[5:]
	var tape []any
	for range count {
		if len(b) < 2 {
			return nil, errInvalidArg
		}
		tag := binary.LittleEndian.Uint16(b)
		b = b[2:]
		switch tag {
		case 1, 257:
			tape = append(tape, tag == 257)
		case 2560:
			if len(b) < 4 {
				return nil, errInvalidArg
			}
			n := int(binary.LittleEndian.Uint32(b))
			b = b[4:]
			if n < 1 || n > 8 || len(b) < n {
				return nil, errInvalidArg
			}
			x := int64(int8(b[n-1]))
			for i := n - 2; i >= 0; i-- {
				x = (x << 8) | int64(b[i])
			}
			tape = append(tape, x)
			b = b[n:]
		default:
			return nil, errInvalidArg
		}
	}
	if len(b) != 0 {
		return nil, errInvalidArg
	}
	return tape, nil
}
