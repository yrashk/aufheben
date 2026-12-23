# More examples

## Address and recursive generator update

The selections include the
upstream address generators, five IPv6 formatting cases with a byte adapter
and six recursive generator tests. The local derandomize option currently
uses seed zero. Recursive failure shrinking is still open.

## Unused text on replay

An unused V1 string may contain any 32-bit words. The decoder checks
the declared length and keeps a record with non-scalar words as raw
data. Drawing that record as text still fails. The [native regression](../tests/sized-native.test.ts)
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
price at the end. Try this in the [counted tests](../tests/counted.test.ts).

```typescript
const blob = encode([2n, 3n, 4n, 8n]);
const program = { kind: "counted-sum", lo: 0n, hi: 8n, sized: true, fail_at: 7n } as const;
const answer = dispatch({ op: "replay", program, blob });
```

Replay reads the 2, then adds 3 and 4. Seven reaches the threshold.
Raise it to `8n` and replay passes. Both runs save only `[2n, 3n, 4n]`.
Run `npx vitest run tests/counted.test.ts` after building the package.

## Why does 66 work when 65 fails?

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
