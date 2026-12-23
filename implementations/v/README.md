# Hegel in V

This native subset uses V 0.5.3 (`c5e0272`) on Linux x86-64. The
[weekly.2026.50 compiler](https://github.com/vlang/v/releases/tag/weekly.2026.50)
includes TCC. The tested `v_linux.zip` had SHA-256
`4d0a715a2aaf048249138f030771e550102efe4525cb259ef71e5e2c3b7cad29`.

## Check and replay

Run from `implementations/v` with that release's `v` on PATH.

```sh
mkdir -p build
v -cc tcc -o build/worker .
v -cc tcc test hegel
build/worker ../../fixtures
```

Without an argument the worker reads one JSON request per line. With
the directory argument it matched 544 frozen runs, 18,627 callbacks
and 134 independent failure replays. It skipped 195 unsupported runs.

The native property below rejects odd draws, then looks for an even
counterexample to the claim that every value is below 17. The
minimum is 18. The test suite repeats this check across 16 seeds and
changes the predicate to verify that the old failure no longer reproduces.

```v
import hegel

fn property(x i64) hegel.Verdict {
    if x % 2 != 0 { return .reject }
    if x >= 17 { return .fail }
    return .pass
}

fn main() {
    g := hegel.Integers{low: 0, high: 255}
    r := g.check(hegel.Settings{seed: 7, budget: 128}, property)!
    assert r.status == .fail
    assert g.replay(r.blob, property)!.draws == [i64(18)]
}
```

`Integers.inspect` returns the callback verdict even when a modified
predicate passes. `Integers.replay` requires a failure. The worker uses
`inspect` to let independent controls distinguish a changed verdict
from a broken decoder.

## Differential checks

From `properties` with hegeltest 0.6.1 and libhegel 0.53.8, the
following campaigns matched 256 scalar and 216 collection and dependent
programs. All 87 scalar failures replayed, with 87 passing controls.

```bash
w=../implementations/v/build/worker
python differential.py --family boolean --family weighted --family integer \
  --family wide --family threshold --family even --family mapped --family mapped-even \
  --cases 32 --seed 1452112 --vary-budget --out /tmp/v211.json --worker "$w"
python recheck.py /tmp/v211.json --replay-only --check-fixed --worker "$w"
python differential.py --family dependent --family list --family filter \
  --family flatmap --family permutation --family subsequence --family dict \
  --family flags --family palette --cases 24 --seed 1452113 --vary-budget \
  --out /tmp/v211series.json --worker "$w"
```

The initial scalar campaign had two discrepancies in wide ranges.
The reduced program used seed `4354685564938297413`, budget 31 and
bounds −2⁵⁹ through 2⁵⁹−1. On draw 21, the initial implementation
gave 16799532604653696 instead of 16799532604653694. Preserving
the last bits during exponential tail reduction fixed it. The native
tests retain this case and a separate missing factorial landmark.

## Limits

The scalar API uses signed 64-bit bounds and unsigned 64-bit seeds.
Affine results must fit the signed range. Shrinking requires a span
of at most `max_i64 - 5`. Scalar tape replay accepts raw and zlib
envelopes. Exact compression for all short payloads is unverified.
Series support covers generation and copy attempts. Collection
shrinking, general nested composition, floating draws, arbitrary-width
integers, clone schedules and database behavior remain open.
