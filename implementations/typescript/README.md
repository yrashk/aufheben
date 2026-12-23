# TypeScript

<!-- manual:1 -->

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

hegel.test(tc => {
  const amount = tc.draw(gs.bigIntegers({ minValue: 1n }));
  const [a, b] = split(amount);
  if (a + b !== amount) throw Error("lost a unit");
}, { seed: 42n, testCases: 100 });
```

```sh
node split.ts
```

Expect a quiet exit. Return `[half, half]` instead and splitting one gives two
zeroes.

## What could still pass?

A split into zero and the entire amount conserves the total. Also require the shares to differ by at most one unit. If the first share must receive the extra unit, specify that separately.

## Repeat a failure

Run `node split.ts` again with seed `42n` and 100 trials. The first amount still
triggers `lost a unit`. Restore the remainder in the second share.
