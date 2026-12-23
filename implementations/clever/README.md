# Hegel in Clever

## Write a property

The second draw uses the first as its lower bound. Clever’s law runner
chooses the seeds. The local Hegel sampler generates both integers.

```clever
fun bounded(seed: U64): Bool {
    var root = stream(seed)
    var s = root.child(false)
    val x = s.integer(-32,32)
    val y = s.integer(x,32)
    x >= -32 && x <= y && y <= 32
}
law orderedDraws(seed: U64): bounded(seed)
```

This example is part of [worker.clvr](worker.clvr). In
`implementations/clever`, run the following commands with
[Clever 0.4.0](https://github.com/cleverlang/cleverlang/releases/tag/v0.4.0).

```sh
clever check worker.clvr
clever test worker.clvr --law orderedDraws --n 12 --seed 42
```

The law runner exercised 248 inputs including its own boundary cases.
This is a randomized test. It does not establish a formal proof.

## Replay an affine failure

The tape records the choice 8. The map `2*x + 1` turns that into
17 for the callback. Raising the threshold to 18 makes the old
counterexample pass.

```clever
fun repaired(): Bool {
    val g = Integers(0,20,2,1)
    val blob = rawBlob(8)
    g.replay(blob) { y -> y >= 17 } && !g.replay(blob) { y -> y >= 18 }
}
law affineReplay(): repaired()
```

Run both replay laws from the package directory.

```sh
clever test worker.clvr --law affineReplay --n 12 --seed 42
clever test worker.clvr --law signedTape --n 12 --seed 42
```

The affine example passed. The signed tape law checked 248 inputs.
`Integers.replay` returns true only if the recorded choice is valid
and still fails. Use `Integers.inspect` to get the choice and the
mapped value independently of the predicate.

## Build and run

The tested Linux x86-64 distribution was
`clever-0.4.0-linux-x86_64.tar.gz`, SHA-256
`3ebc234161a11873835ed7b9d195b41e2bb0abd4b8aeeb9ca5459b75be1a6bcb`.

```sh
clever c worker.clvr --exe --link -lm -o worker
printf '%s\n' '{"program":{"kind":"integer","lo":-5,"hi":6},"budget":3,"seed":1}' | ./worker
cd ../..
implementations/clever/worker fixtures/*.json fixtures/oracle/*.json
```

The sample returns the three draws 0, 1 and 4. The worker takes one
JSON request per line. File arguments instead select the standalone
verifier, which compares supported histories to the frozen corpus.

Run the verifier from the repository root. Clever confines file reads
to the current directory tree. The worker requests a 256 MiB heap
limit for the largest frozen input. It matched 259 histories and 8,632
callbacks, skipping 480 unsupported histories. It also independently
replayed 134 saved failures from the skipped histories, comparing
the last event and the consumed integer.

## Limits

This first version generates Booleans, weighted Booleans, signed
64-bit bounded integers and affine maps with signed 64-bit outputs.
It supports parity and divisibility rejection and the corresponding
filter health check. It accepts unsigned 64-bit seeds and test budgets
from 1 through 10,000. Unsupported requests return a worker error.
Replay accepts raw and zlib envelopes with one signed 64-bit integer
or affine draw. The worker emits a canonical raw tape for the consumed
choice. Compressed output, multi-choice callbacks, failure generation,
shrinking, arbitrary-width integers,
collections and stateful generators remain open.

The native law exercises dependent bounds directly. The worker does
not yet expose dependent programs with span copying. Gamma sampling
bounds the rejection loop at 1,024 attempts and returns zero if all
attempts fail. This limit was never observed in the sampled campaigns.

## Differential checks

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run
these Bash commands. The [fresh report](../../properties/reports/clever-generation.json)
covers 672 programs across 14 families.

```bash
families=()
for f in boolean integer wide sparse exhausted integer-{edges,int63,landmarks,tails} \
         weighted probability-{edges,neighbors,mantissa,half}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --seed 1452213 --cases 48 --vary-budget \
  --out /tmp/clever-generation.json --worker ../implementations/clever/worker
```

The first run serialized probabilities zero and one as integer
tokens. They now use `0.0` and `1.0`. Another discrepancy involved
large integer draws. With seed `13156751560551314559`, budget 1 and
bounds −4611686018428828416 through −4035225266125404928, the first draw
was −4476545115284343808. The reference returned −4476545115284280320.
Extracting the integral exponent before calling `log2` on the normalized
fraction fixed the rounding of both endpoints.

## Replay controls

Run from `properties/` after building the worker.

```sh
worker=../implementations/clever/worker
python scalar_replay.py --seed 1452225 --cases 16 --worker "$worker"
python recheck.py reports/blood-scalar.json --replay-only --check-fixed --worker "$worker"
```

The first command checked 812 envelope variants including legacy
widths, extra choices, truncated inputs and clone nesting through the
100-level limit. The second independently replayed 498 failure tapes
and checked each one again with a changed predicate. The other 174
programs supplied no failure tape. Both runs had zero differences.
