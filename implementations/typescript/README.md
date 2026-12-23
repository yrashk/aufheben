# Native TypeScript subset

## Draw beyond machine integers

Build a generator with a minimum of 2²⁰⁰. Use JavaScript bigint literals for
the bound and seed to keep both exact.

[Reproduce](#reproduce)

```ts
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";

hegel.test(tc => {
  const x = tc.draw(gs.bigIntegers({ minValue: 2n ** 200n }));
  if (x < 2n ** 200n) throw Error("below lower bound");
}, { seed: 42n, testCases: 100 });
```

### What to expect

The minimum itself is valid. Change the comparison to `<=` and that endpoint
becomes a counterexample.

---

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The private package preserves the import paths of
[hegeldev/hegel TypeScript 0.6.8](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/typescript).
The public API, tests, build configuration and generation algorithms
are adapted from that revision and libhegel 0.53.8 under [MIT](LICENSE.hegel).
The runtime uses TypeScript compiled to JavaScript and Node built-ins.
It has no runtime package dependencies.

## Reproduce

Tested on Node 24.22.3 and TypeScript 5.9.3. Node 24 provides JSON
source tokens and raw decimal output for integers beyond the safe range.
The verifier compares the wire representation before decoding tags.

```sh
npm ci
npm test
node dist/verify.js
cd ../../properties
worker=../implementations/typescript/dist/worker.js
for name in typescript-primitives unsigned64 uuid bigint-before bigint typescript-shrink typescript-lists typescript-composition unsigned-threshold-before unsigned-threshold typescript-addresses typescript-trees typescript-strings typescript-floats typescript-48 float-adjacent; do
  python differential.py --replay-all reports/$name.json --worker node "$worker"
done
python audit.py --out /tmp/typescript-audit.json --worker node "$worker"
python differential.py --family bigint --cases 600 --vary-budget --out /tmp/fresh.json --worker node "$worker"
python differential.py --family integer --cases 12 --vary-budget --seed 4628297716282153373 --control --out /tmp/control.json --worker node "$worker"
```

All 157 tests pass, including the pinned upstream tests for text, binary
and floats. The native verifier requires every frozen program to be
supported. Including the 24 child-stream examples from `properties/fixtures`,
it matched 763 runs, 26,554 calls and 220 failure replays.
The control command deliberately alters forced flags.

The worker supports integer and affine thresholds, failure windows,
divisibility assumptions, rejection budgets, filter health checks,
booleans, weighted booleans, UUIDs, integer lists and list sums.
Composition includes dependent integer bounds, tuples, branches, sampled
values, nested sequences, permutations, subsequences, finite dictionaries,
unique lists, sets, flat maps and filters. The portable dictionary program
does not yet expose the TypeScript maps API. Public UUIDs have hyphens. The
portable worker removes them and implements Python's optional nil branch.

The synchronous runner supports tc.assume, tc.reject and scalar integer
shrinking. Arrays support size bounds, mapped and filtered elements and uniqueness.
The list reducer covers nonnegative integer lists with tested minimum sizes from zero through five.
The Hegel builder accepts deterministic raw and zlib-compressed tapes
containing integers, booleans, bytes, strings and floats.

```ts
new hegel.Hegel(tc => {
  const x = tc.draw(gs.integers({ minValue: 0, maxValue: 1023 }));
  if (x >= 132) throw Error("failed at " + x);
}).reproduceFailure("AAEAAAAACgIAAACEAA==").runSync();
```

This example throws at 132. A fixed property produces a replay error.
General multi-choice shrinking, failure identity, arbitrary nested mutation,
async and browser APIs, most generators, stateful tests, persistent databases,
observability and the rest of the settings surface remain open. The scalar
reducer is validated for positive thresholds on ranges containing zero.

## Address and recursive generator update

The selections include the
upstream address generators, five IPv6 formatting cases with a byte adapter
and six recursive generator tests. The local derandomize option currently
uses seed zero. Recursive failure shrinking is still open.

## Text and binary data

The original text and binary test files exercise text, characters, Unicode
categories, alphabet filters and byte buffers. The portable generator uses
scalar intervals and Hegel’s string constants. Public category filtering
uses the Node Unicode tables and supports ASCII, Latin-1 and UTF-8 codecs.
Other codecs and cross-version Unicode category drift are untested.
Raw choice tapes support bytes and strings. General string and byte shrinking remains open. Replay the 500 fresh programs
from properties/ with the worker command above and reports/typescript-strings.json.

## Floating-point choices and mixed replay

The raw choice is always binary64. The worker encodes the returned number
separately, including the binary32 conversion and finite overflow remapping.
Raw bit storage preserves NaN payloads and signed zero through replay.
The original frontend tests cover bounded, exclusive, subnormal and width
options. Differential comparisons cover inclusive bounds and defaults.
The [mixed replay test](tests/float-native.test.ts) consumes real oracle
blobs with both deterministic encodings. The encoder still emits only raw
blobs. Compressed output identity, general float shrinking and nondeterministic
tapes remain open.

## Public and portable behavior

The [original Node control](../../baselines/workers/typescript-control.mjs)
checks NaN canonicalization and empty alphabets. After building, run
`node ../../baselines/workers/typescript-control.mjs . --native` here.
Public float draws canonicalize NaNs. The raw tape and the portable worker
retain the payload. Public text draws reject an empty alphabet with positive
maximum length using RangeError. The original throws LibhegelError.
The portable program follows the Python oracle and returns an empty string
without a choice when the minimum is zero and the alphabet is empty.

### Mixed tuple worker

After building, run from `properties/` to check generation, native
replay, consumed choice bytes and three incompatible-program controls.

```sh
for campaign in campaign unbounded repeated seams; do
  python -S mixed_campaign.py --offline "reports/mixed-$campaign.json" --worker 'node ../implementations/typescript/dist/worker.js'
done
```

The [live campaign](../../properties/README.md#signed-integer-boundaries-in-mixed-tuples)
also sends re-encoded tapes back through the Rust reference.

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover one fixed-size collection with two integers in 0…hi and a positive
sum threshold. The reducer confirms failures, replays interrupted attempts
and redistributes values. The worker can also replay a shorter failing
prefix and return its consumed choices.

### Shrinking required lists

A variable list requiring three or more items now enters the reducer.
The engine tries deletions between repeated windows of up to four choices.
Matching windows must agree about which continuation flags were forced.
Different deletions can interrupt at the same prefix. Each interruption
appears in the trace, even when the final list is unchanged.

The [saved list checks](../../properties/README.md#checking-the-saved-list-regressions)
and 528 varied-budget sum programs matched 667 traces in total, with
495 independent replays and 495 raised thresholds. General predicates
and nested list reduction remain open.

### List pass order and replay

All [114 saved histories](../../properties/README.md#strict-list-replay-after-a-threshold-change)
matched, including the probe after deleting an item at seed 1451900.
All 55 failure tapes reproduced and showed a passing callback when the
threshold increased. The seven focused checks also exercise unused
choices, malformed tapes, changed bounds and a missing predicate.

### Counted draws

The native extension returns an array of bigints. Its length is the
first integer choice. With `sized`, each element ranges from zero to
the maximum divided by the length, rounded down.

```ts
import { execute } from "@hegeldev/hegel";

const result = execute(tc => {
  const xs = tc.drawCounted(6, { sized: true });
  tc.assume(xs.length % 3 === 0);
  if (xs.length) throw Error("nonempty multiple of three");
}, { seed: 55n, testCases: 32 });
```

This example reduces to three zeros. Use one counted draw per case
and a predicate on the count alone. Generation supports maxima from
zero through 65. Shrinking a positive minimum requires a maximum at
most ten. See the [native tests](tests/counted.test.ts) for replay
and the repeated-element regression at seed 16.

### Why does 66 work when 65 fails?

A saved case starts with a count of two followed by the integers one
and 33. With a budget of 66, each of the two readings can reach 33.
Replay the recording and inspect the three choices, including the count.

```ts
import { replay } from "@hegeldev/hegel";

const saved = "AXicY2YAAi5GIMEEoRghlCIAAlUASQ==";
const result = replay(tc => {
  const readings = tc.drawCounted(66, { sized: true });
  if (readings.length === 2) throw Error("unexpected pair");
}, saved);
console.log(result.tc.nodes.map(node => node.value));
```

Expect `[2n, 1n, 33n]`. Change 66 to 65. Each reading is now limited
to 32, so replay rejects the last choice before the property can fail.
Replay accepts a maximum up to `Number.MAX_SAFE_INTEGER` because the
recording tells it exactly how many readings to consume.

## Child streams

```ts
hegel.test(tc => {
  const child = tc.clone().clone();
  const x = child.draw(gs.integers({ minValue: 0, maxValue: 100 }));
  if (x >= 17) throw Error("failed at " + x);
}, { seed: 1n, testCases: 50 });
```

The example shrinks to 17. A child has a separate replay cursor.
Two siblings may draw in either order. The recorded tree preserves
their creation order. The worker supports interleaved integer and
Boolean draws with shrinking disabled. Shrinking covers one integer
or an integer pair inside a chain and two root children with one
integer apiece. Pair bounds must match or both lower bounds must be
zero. Arbitrary nested shrinking and asynchronous schedules remain open.

From `properties/`, run the following in Bash with hegeltest 0.6.1 and
libhegel 0.53.8. The 26 families matched all 312 generated programs,
including 237 failures. All 237 replayed independently, then passed
with the changed predicate. The other 75 supplied no failure tape.
Another 1,637 replay edits checked missing choices, type changes,
widened and excluded bounds, and 80 reordered draws.

```bash
worker=../implementations/typescript/dist/worker.js
families=()
for family in $(python -c 'import json; print(*sorted({x["family"] for x in json.load(open("reports/matrix.json"))["inputs"] if x["family"].startswith("clone-")}))'); do
  families+=(--family "$family")
done
python differential.py "${families[@]}" --vary-budget --cases 12 --seed 1452119 \
  --out /tmp/typescript-clones.json --worker node "$worker"
python recheck.py /tmp/typescript-clones.json --replay-only --check-fixed --worker "node $worker"
python clone_replay.py /tmp/typescript-clones.json --worker "node $worker"
```

## Unused text on replay

An unused V1 string may contain any 32-bit words. The decoder checks
the declared length and keeps a record with non-scalar words as raw
data. Drawing that record as text still fails. The [native regression](tests/sized-native.test.ts)
checks both surrogate endpoints, U+110000, 0xffffffff and truncation.

## Can two recordings hold the same number?

Yes. A replay can recover the number even if it would save the number
differently. Try this in the package directory after `npm run build`.
The example uses the internal recording codec so you can inspect the bytes.

```js
import { encode, decode } from "./dist/blob.js";

const pattern = 0x01000100010001000100n;
const x = pattern + (pattern << 8032n) + (1n << 8112n);
const saved = encode([x]);
const alternate = "AXicY2RgYGDg+s7MwMDACIejYBSMguEM4HmdEQAnCgER";

console.log(decode(alternate)[0] === x);
console.log(saved === alternate);
console.log(encode(decode(alternate)) === saved);
```

Save as `compare.mjs` and run `node compare.mjs`. Expect `true`, `false`,
`true`. The alternate recording came from Node 24.22.3's zlib writer.
Both recordings contain the same 1,025-byte body. Saving either one again
with the native codec produces the bytes from the pinned Rust writer.

## Which prices belong to the receipt?

A receipt starts with the number of items. The recording has a spare
price at the end. Try this in the [counted tests](tests/counted.test.ts).

```typescript
const blob = encode([2n, 3n, 4n, 8n]);
const program = { kind: "counted-sum", lo: 0n, hi: 8n, sized: true, fail_at: 7n } as const;
const answer = dispatch({ op: "replay", program, blob });
```

Replay reads the 2, then adds 3 and 4. Seven reaches the threshold.
Raise it to `8n` and replay passes. Both runs save only `[2n, 3n, 4n]`.
Run `npx vitest run tests/counted.test.ts` after building the package.

## Can a shared limit silence the alarm?

A meter sends up to ten readings and raises an alarm if they add up
to 13 or more. Run the same seed twice after building the worker.

```sh
node dist/worker.js <<'END'
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":13,"shrink":false},"seed":275,"budget":1}
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":true,"fail_at":13,"shrink":false},"seed":275,"budget":1}
END
```

The first number in each tape tells you how many readings to expect.

| Limit | First tape | Total | Result |
| --- | --- | ---: | --- |
| Ten per reading | `[3, 7, 3, 3]` | 13 | Fail |
| Ten shared | `[3, 2, 1, 1]` | 4 | Pass |

Sharing gives each reading at most three units. Lower `fail_at` to
four to see both packets trigger the alarm. With shrinking off, the
runner keeps the packet that first triggered it.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts. Watch the
first three probes by sending this line to the worker.

```json
{"seed":0,"budget":2,"program":{"kind":"counted-sum","lo":0,"hi":5,"sized":false,"fail_at":0,"fail_through":0,"shrink":true}}
```

| Draws | What the meter received | Verdict |
| --- | --- | --- |
| `[1, 4]` | One reading of four | Pass |
| `[5, 2, 3, 0, 4, 5]` | Five readings totaling fourteen | Pass |
| `[2]` | A count of two with no readings available | Interrupted |

Add `"multiple_of": 3` inside `program`. The first two totals now
get rejected. The third probe still runs out of readings. The final
tape stays `[0]`, the count followed by no readings.

## Which reading broke the silence?

A disconnected meter should report only zeros. The first packet to
break that rule contains a one and a zero. Can we drop either reading?

Send this request to the worker.

```json
{"seed":42,"budget":16,"program":{"kind":"counted-sum","lo":0,"hi":2,"sized":false,"fail_at":1,"shrink":true}}
```

The runner tries an empty packet. It passes. Keeping just the first
reading still exposes the signal, so the runner accepts `[1, 1]`.
The first one is the count. Replacing the remaining reading with
zero makes the test pass again.

Add `"fail_through": 1` inside `program`. The last probe, `[1, 2]`,
now passes. The smallest failure stays the same under both rules.

## Can seven shrink to one?

Send the request below to the worker. Look for the first failure
and the two attempts marked `"accepted": true`.

```json
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":1,"shrink":true}}
```

| Readings | Tape | What changed |
| --- | --- | --- |
| 7, 3, 3 | `[3, 7, 3, 3]` | First signal |
| 7 | `[1, 7]` | Dropped the last two readings |
| 1 | `[1, 1]` | Lowered the remaining reading |

Why does `[7]` appear twice in the trace? Removing the count leaves
seven in the count position. Each attempt now asks for seven readings
and has none left. Both are interrupted. A single reading of seven
needs **two** choices, `[1, 7]`.
