import { test, expect } from "vitest";
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";
import { encode, decode } from "../dist/blob.js";
test("generated scalar and byte lengths across the sampling boundary", () => {
  hegel.test(
    (tc) => {
      const size = tc.draw(gs.integers({ minValue: 0, maxValue: 110 }));
      const n = tc.draw(gs.integers({ minValue: 255, maxValue: 258 }));
      const alphabet = Array.from({ length: n }, (_, i) => String.fromCodePoint(0x1f600 + i)).join(
        "",
      );
      const opts = { minSize: size, maxSize: size };
      const value = tc.draw(gs.text({ ...opts, alphabet }));
      expect([...value]).toHaveLength(size);
      expect([...value].every((c) => alphabet.includes(c))).toBe(true);
      expect(tc.draw(gs.binary(opts))).toHaveLength(size);
    },
    { seed: 983345n, testCases: 100 },
  );
});
test("raw replay preserves scalar counts, null bytes and byte-array ownership", () => {
  const data = Uint8Array.of(0, 255);
  const blob = encode(["🙂\0", data]);
  expect(decode(blob)).toEqual(["🙂\0", data]);
  const outcome = hegel.replay((tc) => {
    expect(tc.draw(gs.text({ minSize: 2, maxSize: 2 }))).toBe("🙂\0");
    const v = tc.draw(gs.binary({ minSize: 2, maxSize: 2 }));
    expect(v).toEqual(data);
    v.fill(1);
    throw Error("counterexample");
  }, blob);
  expect(outcome.error).toEqual(Error("counterexample"));
  expect(outcome.tc.nodes[1].value).toEqual(data);
  expect(() => hegel.replay((tc) => tc.draw(gs.text({ alphabet: "a" })), blob)).toThrow(
    /invalid string/,
  );
  expect(() => decode(blob.slice(0, -4))).toThrow();
});

test("unused text checks length but only drawn text needs Unicode scalars", () => {
  for (const word of [0xd800, 0xdfff, 0x110000, 0xffffffff]) {
    const data = Buffer.from(encode([1n, "abc"], false), "base64");
    data.writeUInt32LE(word, data.length - 8);
    const blob = data.toString("base64");
    expect(encode(decode(blob), false)).toBe(blob);
    const first = (tc: hegel.TestCase) => tc.draw(gs.integers({ minValue: 0, maxValue: 2 }));
    expect(hegel.replay(tc => { throw first(tc); }, blob).error).toBe(1);
    expect(() => hegel.replay(tc => {
      first(tc);
      tc.draw(gs.text({ minSize: 3, maxSize: 3 }));
    }, blob)).toThrow("invalid string choice");
    expect(() => decode(data.subarray(0, -1).toString("base64"))).toThrow("truncated choice");
  }
});
