# Aufheben for Nim

Tested with 64-bit Nim 2.2.4 on Linux. Uses the standard library and system math functions. The package needs no Hegel installation. The verifier reads the shared corpus from this checkout.

```nim
import aufheben
integers(-100,100).check(proc(x:int):bool = x*x >= 0, seed=123)
```

Run from this directory with `nimble test` or directly with

```sh
nim c -r --path:src -o:build/check tests/check.nim
nim c --path:src -o:build/worker worker.nim
```

The worker accepts the [portable JSON-lines protocol](../../properties/README.md). Its initial scope covers 626 runs, 21,875 calls and 196 actual failure replays. The verifier explicitly skips the remaining 65 float, text, binary and tree runs. Portable shrinking covers the tested scalar, affine and nonnegative list-sum predicates. Raw blobs support booleans and signed 64-bit integers. The typed API currently offers integer and boolean generators, mapping, sampling and first-failure checks. General callback shrinking, compressed replay and the broader [conformance gaps](../../CONFORMANCE.md) remain open.

Distribution algorithms and wire behavior derive from Hegel and the other Aufheben ports. See [the upstream license](LICENSE.hegel) and [source inventory](../PORTS.md).
