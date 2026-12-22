# Aufheben for Nim

Tested with 64-bit Nim 2.2.4 on Linux. Uses the standard library and system math functions plus zlib 1.2.9 or later (headers and `-lz`) for replay. The package needs no Hegel installation. The verifier reads the shared corpus from this checkout.

```nim
import aufheben
integers(-100,100).check(proc(x:int):bool = x*x >= 0, seed=123)
```

Run from this directory with `nimble test` or directly with

```sh
nim c -r --path:src -o:build/check tests/check.nim
nim c --path:src -o:build/worker worker.nim
```

The worker accepts the [portable JSON-lines protocol](../../properties/README.md). Its scope covers 701 runs, 24,005 calls and 196 actual failure replays. The verifier includes both floating-point widths, comparing every raw binary64 choice and returned bit string. Portable shrinking covers the tested scalar, affine and nonnegative list-sum predicates. Raw blobs support booleans and signed 64-bit integers. The typed API currently offers integer, boolean, float, text and byte generators, mapping, sampling and first-failure checks. General callback shrinking, compressed replay and the broader [conformance gaps](../../CONFORMANCE.md) remain open.

Distribution algorithms and wire behavior derive from Hegel and the other Aufheben ports. See [the upstream license](LICENSE.hegel) and [source inventory](../PORTS.md).

Binary recursive trees matched all 300 programs from the [tree campaign](../../properties/reports/trees.json). The [string campaign](../../properties/reports/nim-strings.json) identified one Unicode discrepancy in 240 programs, fixed by correcting bounded index sampling. All 240 and [400 new Unicode inputs](../../properties/reports/unicode-index.json) then matched.

## Independent checks

From `properties/` with the pinned oracle environment active and the worker built, run

```sh
worker=../implementations/nim/build/worker
python -S conformance.py --worker "$worker"
python audit.py --out /tmp/nim-audit.json --worker "$worker"
python differential.py --replay-all reports/nim-39.json --worker "$worker"
python differential.py --cases 32 --vary-budget --out /tmp/fresh.json --worker "$worker"
python differential.py --control --family threshold --cases 10 --vary-budget --seed 4628297716282153373 --out /tmp/control.json --worker "$worker"
```

The [historical audit](../../properties/reports/nim-audit.json) passed 3,224 inputs and 12 reduced witnesses. The [fresh campaign](../../properties/reports/nim-39.json) matched 1,248 inputs across 39 families. The control deliberately changes a forced flag in eligible traces. Expect eight detected differences for that seed.
