# Blood

Build with [Blood v0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19). The Linux x86-64 release used here has SHA-256 `1ed9c1a22f26a5de04901a0cd2ac4e5dc86fc74dc1151231d30cc01f88a1b9c8`. Blood reports compiler `5e13f0cd`. Tests ran on x86-64 Linux with Clang 21.0.0.

```sh
blood check
blood test
blood build --dev -o worker
printf '%s\n' '{"program":{"kind":"integer","lo":-5,"hi":6},"budget":2,"seed":1}' | ./worker
```

The first call in this example draws zero, and the second draws one. The stream API also works without the worker.

```blood
let root = hegel.Stream.new(1)
let s = root.child(false)
let x = s.integer(-5,6)
let y = s.integer(x,6)
assert x <= y
```

Blood's built-in property runner supplies seeds and test domains through `std.Tape`. The Hegel sampler maintains its own state. The native runner accepts a callback returning a verdict. Here it rejects odd values, shrinks a failure to 18 and saves the choice for independent replay.

```blood
let g = hegel.Integers { low: 0, high: 255 }
let result = g.check(hegel.Settings { seed: 42, budget: 128 }) { x =>
    if x%2 != 0 { hegel.Verdict.Reject }
    else if x >= 17 { hegel.Verdict.Fail }
    else { hegel.Verdict.Pass }
}
if result is .Some(report) {
    assert report.status == hegel.Status.Fail
    assert report.trace[report.trace.len()-1].draw == 18
}
```

For an affine generator, set `scale` and `offset` on `Integers`. The predicate receives the mapped draw while the tape stores the raw choice. A stable failure triggers five confirmation calls, then shrink attempts and a final call. `check` returns `.None` for invalid bounds, a zero budget, overflow in the projection, a failure interval wider than 2⁶³ − 6, or a failure that disappears during confirmation or final replay.

Nine Blood tests cover deterministic draws, dependent bounds, scalar shrinking, affine projections, signed integer encoding, exact replay and changed predicates. Use `BLOOD_NO_VERDICT_CACHE=1 blood test --seeds 64` to run 64 cases for each of the three seeded properties on Blood’s test VM.

To replay a saved scalar failure, send the following line to the worker.

```json
{"op":"replay","program":{"kind":"integer","lo":1,"hi":4,"fail_at":3},"blob":"AAEAAAAACgEAAAAD"}
```

This returns a final failing draw of three. Raising the threshold to four invalidates the failure. The worker reports a final passing event with unchanged draws and tape, while the native `reproduce` and `Integers.replay` APIs return `.None` for a stale predicate. Replay accepts one signed 64-bit choice in raw or zlib envelopes and rejects unsupported layouts. Multi-choice failure generation and shrinking, arbitrary-width integers, floats, recursive generators, collections beyond flatmap flags, cloned streams and database support remain open.

## Differential checks

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run the following Bash commands.

```bash
families=()
for k in boolean integer weighted wide dependent flatmap filter sparse exhausted discard integer-edges integer-int63 integer-landmarks integer-tails probability-edges probability-neighbors probability-mantissa probability-half dependent-edges dependent-compact filter-boundaries; do
  families+=(--family "$k")
done
python differential.py "${families[@]}" --cases 32 --seed 1452111 --vary-budget \
  --out /tmp/blood211.json --worker ../implementations/blood/worker
```

All 672 varied-budget histories matched. Earlier programs revealed missed copies of repeated choices after ten valid examples, and a rounding discrepancy in the integer distribution's tails. The worker now keeps a history of typed draw positions and performs the same range reduction as the other engines. These are finite comparisons.

The first four-family run had 25 discrepancies in 64 programs. Rechecking those inputs, four reductions and the 672 fresh programs produced zero differences. For example, the reduced dependent case uses seed `15755400384261495949`, bounds 0 through 1 and an 11-call budget. It exercises the first callback where a copied choice can affect the stream.

The following run verified 47 original failures and 47 changed predicates, with 17 nonfailures skipped.

```sh
python recheck.py reports/v-generation.json --family threshold --family even \
  --replay-only --check-fixed --worker ../implementations/blood/worker
```

The scalar campaign below matched all 672 generated histories, 498 independent replays and 498 changed predicates. A shifted window at seed `15848095250000803173` exposed a tape mismatch. For a final choice of −2⁶² the raw payload is 18 bytes. The encoder now emits the smaller 17-byte zlib payload, matching the reference.

```bash
families=()
for k in threshold even mapped mapped-even unsigned-threshold window sparse-threshold divisible divisible-window negative-window offset-threshold crossing-window shifted-window shifted-divisible mapped-window descending-map integer-byte-window integer-tag-window int32-window signed-endpoints bounded-integral; do
  families+=(--family "$k")
done
python differential.py "${families[@]}" --cases 32 --seed 1452121 --vary-budget \
  --out /tmp/blood212z.json --worker ../implementations/blood/worker
python recheck.py /tmp/blood212z.json --replay --check-fixed --worker ../implementations/blood/worker
```

## Frozen corpus

From this directory run `./worker --verify`. The native verifier compares complete events and results for supported programs. It matched 464 of 739 histories, comprising 16,153 callbacks, and independently verified 134 failure blobs and final events. It skipped 275 histories. The skipped histories do not count as generation matches.
