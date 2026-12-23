import { test, expect } from "vitest";
import { inflateSync } from "node:zlib";
import { shortDeflate } from "../dist/short-deflate.js";
import { encode, decode } from "../dist/blob.js";

test.each([1, 2, 3, 4, 7, 13, 16, 32, 49, 64])(
  "short blocks decode independently with period %i",
  (period) => {
    for (let size = 0; size <= 300; size++) {
      const input = Buffer.from(
        Array.from(
          { length: size },
          (_, i) => ((i % period) * 131 + 254) & 255,
        ),
      );
      expect(inflateSync(shortDeflate(input))).toEqual(input);
    }
  },
);

test("three-byte matches and equal-size envelopes", () => {
  const values = [true, 2n, true, 2n, false];
  const encoded = "AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU=";
  expect(encode(values)).toBe(encoded);
  expect(decode(encoded)).toEqual(values);
  expect(encode([true, 2n, true, 4n, false])).toBe(
    "AAUAAAABAQAKAQAAAAIBAQAKAQAAAAQBAA==",
  );
});

test("the 75-byte body uses the reference dynamic block", () => {
  expect(encode([(1n << 511n) + 2n])).toBe(
    "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==",
  );
});

test("300-byte body emits length 258 without extra bits", () => {
  expect(encode([1n << 2312n])).toBe(
    "AXic7cAxAQAADMIw+k7G/IsEBxggKO7RNBg2EAAw",
  );
});

test("a repeated prefix 4,050 bytes away uses the final distance slot", () => {
  const prefix = 91020243411355680035258945n;
  const x = prefix + (prefix << 32400n) + (1n << 32680n);
  expect(encode([x])).toBe(
    "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW",
  );
});

test("1,024-byte body uses the reference dynamic block", () => {
  expect(encode([1n << 8104n])).toBe(
    "AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg==",
  );
});

test("limit header codes to seven bits", () => {
  // Seed 713414 reduced to the choices that still require redistribution.
  const values = [
    -63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983,
    -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741, 335,
    -981, -32768, 20419, -571, 17403, 8989, -3263,
  ].map(BigInt);
  expect(encode(values)).toBe(
    "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=",
  );
});

test("a different encoding of the same 1,025-byte body is normalized", () => {
  const pattern = 0x01000100010001000100n;
  const x = pattern + (pattern << 8032n) + (1n << 8112n);
  const alternate = "AXicY2RgYGDg+s7MwMDACIejYBSMguEM4HmdEQAnCgER";
  expect(decode(alternate)).toEqual([x]);
  expect(encode(decode(alternate))).toBe(
    "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER",
  );
});
