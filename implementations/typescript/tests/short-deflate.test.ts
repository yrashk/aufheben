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

test("1,024-byte body uses the reference dynamic block", () => {
  expect(encode([1n << 8104n])).toBe(
    "AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg==",
  );
});
