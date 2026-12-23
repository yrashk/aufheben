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

Blood's built-in property runner supplies seeds and test domains through `std.Tape`. The Hegel sampler maintains its own state. Five Blood tests cover deterministic draws, dependent bounds, signed integer encoding, exact replay and changed predicates. Running `BLOOD_NO_VERDICT_CACHE=1 blood test --seeds 64` also passed 64 cases for each of the two seeded properties on Blood’s test VM. To replay a saved scalar failure, send the following line to the worker.

```json
{"op":"replay","program":{"kind":"integer","lo":1,"hi":4,"fail_at":3},"blob":"AAEAAAAACgEAAAAD"}
```

This returns a final failing draw of three. Raising the threshold to four invalidates the failure. The worker reports a final passing event with unchanged draws and tape, while the native `reproduce` API returns `.None` for a stale predicate. Replay accepts one signed 64-bit choice in raw or zlib envelopes and rejects unsupported layouts. General failure generation and shrinking, arbitrary-width integers, floats, recursive generators, collections beyond flatmap flags, cloned streams and database support remain open.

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

## Frozen corpus

From this directory run `./worker --verify`. The native verifier compares complete events and results for supported programs. It matched 330 of 739 histories, comprising 11,245 callbacks. It skipped 409 histories, including the 126 integer failure cases for which it independently checked the original failure blobs and final events. The skipped histories do not count as generation matches.
