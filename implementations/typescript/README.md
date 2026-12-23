# TypeScript

<!-- manual:2 -->

Can a lower bound survive a round trip through a generator when it is larger than a
JavaScript number can represent exactly? Try a 201-bit integer.

## Set up

Use Node 24 and npm. Build the package before importing it by name. Start at the
repository root.

```sh
cd implementations/typescript
npm ci
npm run build
```

## Write a property

Save this as `bounds.ts` in the package directory.

```ts
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";

hegel.test(tc => {
  // Use a bigint bound so the generator never rounds through Number.
  const x = tc.draw(gs.bigIntegers({ minValue: 2n ** 200n }));
  if (x < 2n ** 200n) throw Error("below lower bound");
}, { seed: 42n, testCases: 100 });
```

The `n` suffix keeps arithmetic in bigint. The callback throws if a draw falls below
the minimum.

## Run it

```sh
node bounds.ts
```

The command exits quietly after 100 trials.

## See it fail

Replace `x <` with `x <=` and run again. The exact minimum is legal, so the first
draw now throws. Restore the strict comparison.

## Try it yourself

Move the minimum up by one. Using `2n ** 200n + 1n` tests a value a floating-point
number would round down.

## Test a function

Create `split.ts`. Split an amount into two shares and check that no units disappear.

```ts
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";

function split(amount: bigint) {
  const half = amount / 2n;
  return [half, amount - half];
}

const property = (tc: hegel.TestCase) => {
  const amount = tc.draw(gs.bigIntegers({ minValue: 1n }));
  const [a, b] = split(amount);
  if (a + b !== amount) throw Error("lost a unit");
};
// Keep the result so a failure can print its recording before it is thrown.
const result = hegel.execute(property, { seed: 42n, testCases: 100 });
if (result.status === "fail") {
  console.log(result.blob);
  throw result.error;
}
```

```sh
node split.ts
```

Expect a quiet exit. Return `[half, half]` instead and splitting one gives two
zeroes.

## What could still pass?

A split into zero and the entire amount conserves the total. Also require the shares to differ by at most one unit. If the first share must receive the extra unit, specify that separately.

## Repeat a failure

The failing run prints `AAEAAAAACgEAAAAB`, the recording for one unit.
Replace everything from `const result` onward with
`new hegel.Hegel(property).reproduceFailure("AAEAAAAACgEAAAAB").runSync();`.
Run `node split.ts` and expect `lost a unit`.

Restore `[half, amount - half]` and run again. `InvalidReplay` tells you
that this input no longer triggers the error. Restore the `hegel.execute`
call and its failure handler to resume the search.
