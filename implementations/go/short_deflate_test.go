package hegel

import (
	"bytes"
	"compress/zlib"
	"io"
	"slices"
	"testing"
)

func TestShortBlocks(t *testing.T) {
	for size := 0; size <= 64; size++ {
		for _, period := range []int{1, 2, 3, 4, 7, 13, 16, 32, 49, 64} {
			raw := make([]byte, size)
			for i := range raw {
				raw[i] = byte((i%period)*131 + 254)
			}
			r, err := zlib.NewReader(bytes.NewReader(shortDeflate(raw)))
			if err != nil {
				t.Fatal(err)
			}
			got, err := io.ReadAll(r)
			if r.Close() != nil || err != nil || !bytes.Equal(raw, got) {
				t.Fatal(size, period, err)
			}
		}
	}
	tape := []any{true, int64(2), true, int64(2), false}
	b, err := blob(tape)
	if err != nil || b != "AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU=" {
		t.Fatal(b, err)
	}
	out, err := choices(b)
	if err != nil || !slices.Equal(tape, out) {
		t.Fatal(out, err)
	}
}
