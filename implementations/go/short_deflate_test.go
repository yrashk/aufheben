package hegel

import (
	"bytes"
	"compress/zlib"
	"io"
	"math/big"
	"slices"
	"testing"
)

func TestShortBlocks(t *testing.T) {
	for size := 0; size <= 300; size++ {
		for _, period := range []int{1, 2, 3, 4, 7, 13, 16, 32, 49, 64, 128, 193, 257} {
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

func TestSingleBlockLimit(t *testing.T) {
	x := new(big.Int).Lsh(big.NewInt(1), 8104)
	got, err := blob([]any{x})
	if err != nil || got != "AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg==" {
		t.Fatal(got, err)
	}
}

func TestLongDistanceBlock(t *testing.T) {
	prefix, _ := new(big.Int).SetString("91020243411355680035258945", 10)
	x := new(big.Int).Lsh(prefix, 32400)
	x.Add(x, prefix).SetBit(x, 32680, 1)
	got, err := blob([]any{x})
	if err != nil || got != "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW" {
		t.Fatal(got, err)
	}
}

func TestWideOffsetShrink(t *testing.T) {
	edge := new(big.Int).Lsh(big.NewInt(1), 511)
	for _, negative := range []bool{false, true} {
		at := func(d int64) *big.Int {
			v := new(big.Int).Add(edge, big.NewInt(d))
			if negative {
				v.Not(v)
			}
			return v
		}
		p := object{"kind": "integer", "lo": at(1), "hi": at(3), "fail_at": at(2)}
		if negative {
			p["lo"], p["hi"], p["fail_at"], p["fail_through"] = at(3), at(1), at(3), at(2)
		}
		run := program(p, 1, 64)
		result := run["result"].(object)
		if asBig(result["draws"].([]any)[0]).Cmp(at(2)) != 0 {
			t.Fatal(result)
		}
		encoded := result["blob"].(string)
		if !negative && encoded != "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==" {
			t.Fatal(encoded)
		}
		tape, err := choices(encoded)
		if err != nil || len(tape) != 1 || asBig(tape[0]).Cmp(at(2)) != 0 {
			t.Fatal(err, tape)
		}
	}
}

func TestHeaderLengthLimit(t *testing.T) {
	const saved = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
	tape, err := choices(saved)
	if err != nil {
		t.Fatal(err)
	}
	if got, err := blob(tape); err != nil || got != saved {
		t.Fatal(got, err)
	}
}
