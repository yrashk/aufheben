package hegel

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"math"
	"math/big"
	"strings"
	"testing"
)

func TestMixedReferenceReplay(t *testing.T) {
	// From properties/reports/mixed-replay.json, raw and compressed.
	for n, tape := range map[int]string{1: "AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA=", 32: "AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw="} {
		err := replay(func(tc TestCase) {
			x := Draw(tc, Floats[float32]().Min(.5).Max(1.5))
			b := Draw(tc, Binary(n, n))
			s := Draw(tc, Text().Alphabet("🙂").MinSize(n).MaxSize(n))
			if x != 1 || !bytes.Equal(b, make([]byte, n)) || s != strings.Repeat("🙂", n) {
				t.Fatal("incorrect values", x, b, s)
			}
			tc.Fail()
		}, tape)
		if !errors.Is(err, errPropTestFailed) {
			t.Fatal(err)
		}
		// F61: a failure can occur before the end of a valid tape.
		if err := replay(func(tc TestCase) { Draw(tc, Floats[float32]()); tc.Fail() }, tape); !errors.Is(err, errPropTestFailed) {
			t.Fatalf("failure on a valid prefix did not reproduce: %v", err)
		}
		for _, bad := range []testBody{
			func(tc TestCase) {
				Draw(tc, Floats[float32]())
				Draw(tc, Binary(n, n))
				Draw(tc, Text().Alphabet("x").MinSize(n).MaxSize(n))
				tc.Fail()
			},
			func(tc TestCase) {
				Draw(tc, Floats[float32]())
				Draw(tc, Binary(n+1, n+1))
				Draw(tc, Text().Alphabet("🙂").MinSize(n).MaxSize(n))
				tc.Fail()
			},
		} {
			if err := replay(bad, tape); !errors.Is(err, errDidNotReproduce) {
				t.Fatalf("accepted incompatible tape: %v", err)
			}
		}
	}
}

func TestMixedPublicRoundTrip(t *testing.T) {
	bound := power(511)
	g := BigIntegers(new(big.Int).Neg(bound), bound)
	bound.SetInt64(1)
	for _, bits := range []uint64{1 << 63, 0xfff8123456789abc, 0x7ff0000000000000} {
		tape, err := blob([]any{new(big.Int).Neg(power(511)), uint64(math.MaxUint64), floatTag(math.Float64frombits(bits))})
		if err != nil {
			t.Fatal(err)
		}
		err = replay(func(tc TestCase) {
			x := Draw(tc, g)
			if x.Cmp(new(big.Int).Neg(power(511))) != 0 {
				t.Fatal(x)
			}
			x.SetInt64(0)
			if Draw(tc, Integers[uint64](0, math.MaxUint64)) != math.MaxUint64 {
				t.Fatal("uint64")
			}
			if math.Float64bits(Draw(tc, Floats[float64]())) != bits {
				t.Fatal("float bits")
			}
			tc.Fail()
		}, tape)
		if !errors.Is(err, errPropTestFailed) {
			t.Fatal(err)
		}
	}
}

func TestMixedMalformed(t *testing.T) {
	for _, item := range [][]byte{
		{0, 10, 2, 0, 0, 0, 1},     // truncated integer
		{2, 1},                     // truncated float
		{3, 2, 0, 0, 0, 0},         // short bytes
		{4, 1, 0, 0, 0, 0, 216, 0}, // truncated text
		{4, 255, 255, 255, 255},    // impossible length
	} {
		if _, err := choices(base64.StdEncoding.EncodeToString(append([]byte{0, 1, 0, 0, 0}, item...))); err == nil {
			t.Fatalf("accepted %x", item)
		}
	}
}

func TestBigIntegerProperty(t *testing.T) {
	for _, width := range []int{63, 127, 128, 129, 511, 1024} {
		hi := power(width)
		lo := new(big.Int).Neg(hi)
		g := BigIntegers(lo, hi)
		count := 0
		err := Run(func(tc TestCase) {
			x := Draw(tc, g)
			if x.Cmp(lo) < 0 || x.Cmp(hi) > 0 {
				tc.Fail()
			}
			count++
		}, WithSeed(37), WithTestCases(100))
		if err != nil || count != 100 {
			t.Fatalf("width %d, calls %d: %v", width, count, err)
		}
	}
}

func TestUnusedTextWords(t *testing.T) {
	for _, word := range []uint32{0xd800, 0xdfff, 0x110000, 0xffffffff} {
		data := binary.LittleEndian.AppendUint32([]byte{0, 2, 0, 0, 0, 1, 1, 4, 1, 0, 0, 0}, word)
		tape := base64.StdEncoding.EncodeToString(data)
		err := replay(func(tc TestCase) {
			Draw(tc, Booleans())
			tc.Fail()
		}, tape)
		if !errors.Is(err, errPropTestFailed) {
			t.Fatalf("unused word %x: %v", word, err)
		}
		err = replay(func(tc TestCase) {
			Draw(tc, Booleans())
			Draw(tc, Text().MinSize(1).MaxSize(1))
			tc.Fail()
		}, tape)
		if !errors.Is(err, errDidNotReproduce) {
			t.Fatalf("consumed word %x: %v", word, err)
		}
	}
}

func TestFloatEndpointReplay(t *testing.T) {
	negativeZero := float32(math.Copysign(0, -1))
	for _, c := range []struct {
		tape       string
		high, want float32
	}{
		{"AAEAAAAC/////////8c=", negativeZero, negativeZero},
		{"AAEAAAAC/////////8c=", -0x1p74, -0x1p74},
		{"AAEAAAAC/v///////8c=", -0x1p74, -0x1p76},
	} {
		for invert, wantErr := range map[bool]error{false: errPropTestFailed, true: errDidNotReproduce} {
			called := false
			err := replay(func(tc TestCase) {
				x := Draw(tc, Floats[float32]().Max(c.high))
				called = true
				if (math.Float32bits(x) == math.Float32bits(c.want)) != invert {
					tc.Fail()
				}
			}, c.tape)
			if !called || !errors.Is(err, wantErr) {
				t.Fatalf("%+v invert=%t called=%t got %v", c, invert, called, err)
			}
		}
	}
}
