# Native TypeScript subset

The private package preserves the import paths of
[hegeldev/hegel TypeScript 0.6.8](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/typescript).
The public API, tests, build configuration and generation algorithms
are adapted from that revision and libhegel 0.53.8 under [MIT](LICENSE.hegel).
The runtime uses TypeScript compiled to JavaScript and Node built-ins.
It has no runtime package dependencies.

```ts
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";

hegel.test(tc => {
  const x = tc.draw(gs.bigIntegers({ minValue: 2n ** 200n }));
  if (x < 2n ** 200n) throw Error("below lower bound");
}, { seed: 42n, testCases: 100 });
```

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
for name in typescript-primitives unsigned64 uuid bigint-before bigint typescript-shrink typescript-lists typescript-composition unsigned-threshold-before unsigned-threshold; do
  python differential.py --replay-all reports/$name.json --worker node "$worker"
done
python audit.py --out /tmp/typescript-audit.json --worker node "$worker"
python differential.py --family bigint --cases 600 --vary-budget --out /tmp/fresh.json --worker node "$worker"
python differential.py --family integer --cases 12 --vary-budget --seed 4628297716282153373 --control --out /tmp/control.json --worker node "$worker"
```

All 61 selected upstream tests passed. The selection includes the arrays,
booleans, integers, just and sampled-from files, the UUID block from formats,
the first tuple block, map, filter and the first flatMap test. Ten local tests cover
generated intervals, reduced regressions, wire precision, scalar shrinking,
raw failure replay and negative controls. The final command deliberately
fails on nine altered forced flags.

The standalone verifier matched 658 runs and 22,730 calls, including
198 independent replays of oracle blobs. It explicitly skipped 81 runs.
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
The list reducer covers nonnegative integer lists with a zero minimum size.
The Hegel builder accepts raw integer and boolean failure tapes.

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

The suite now passes 85 tests. The additional selections include the
upstream address generators, five IPv6 formatting cases with a byte adapter
and six recursive generator tests. The portable verifier now matches 679
runs and 23,402 calls with 198 blob replays. It skips 60 float, text and
byte runs. Replay reports/typescript-addresses.json and reports/typescript-trees.json
using the worker command above. The local derandomize option currently
uses seed zero. Recursive failure shrinking is still open.

## Text and binary data

The original text and binary test files exercise text, characters, Unicode
categories, alphabet filters and byte buffers. The portable generator uses
scalar intervals and Hegel’s string constants. Public category filtering
uses the Node Unicode tables and supports ASCII, Latin-1 and UTF-8 codecs.
Other codecs and cross-version Unicode category drift are untested.
Raw choice tapes support bytes and strings. General string and byte shrinking
and compressed failure blobs remain open. Replay the 500 fresh programs
from properties/ with the worker command above and reports/typescript-strings.json.
