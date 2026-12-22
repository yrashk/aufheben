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
