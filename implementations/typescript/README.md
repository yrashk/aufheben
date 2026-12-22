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
for name in typescript-primitives unsigned64 uuid bigint-before bigint; do
  python differential.py --replay-all reports/$name.json --worker node "$worker"
done
python differential.py --family bigint --cases 600 --vary-budget --out /tmp/fresh.json --worker node "$worker"
python differential.py --family integer --cases 12 --vary-budget --seed 4628297716282153373 --control --out /tmp/control.json --worker node "$worker"
```

All 34 selected upstream tests passed, comprising the booleans and integers
files and the UUID block from formats.test.ts. Four local tests cover
generated intervals, a reduced regression, wire precision and negative
controls. The final command deliberately fails on nine altered forced flags.

The standalone verifier matched 282 runs and 8,790 calls, skipping 455
unsupported runs explicitly. The worker accepts passing integer, boolean,
weighted boolean and UUID programs. Public UUIDs have hyphens. The portable
worker removes them and implements the Python frontend's optional nil branch.
The synchronous runner propagates the first exception. Failure shrinking,
blob replay, rejection, mutation of repeated draws, async and browser APIs,
most generators, stateful tests, database persistence, reporting and the
rest of the settings surface remain open. No full-port claim is made.
