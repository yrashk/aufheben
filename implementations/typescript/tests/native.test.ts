import { test, expect } from "vitest";
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";
import { parse, stringify, run } from "../dist/portable.js";

test("seeded intervals across the safe integer boundary", () => {
  hegel.test(
    (tc) => {
      const lo = tc.draw(gs.bigIntegers({ minValue: -(1n << 256n), maxValue: 1n << 256n }));
      const hi = lo + BigInt(tc.draw(gs.integers({ minValue: 0, maxValue: 300 })));
      const x = tc.draw(gs.bigIntegers({ minValue: lo, maxValue: hi }));
      expect(x >= lo && x <= hi).toBe(true);
    },
    { seed: 981273n, testCases: 300 },
  );
});
test("large signed integer tokens and probability type survive JSON", () => {
  const s = '{"seed":9007199254740993,"lo":["integer","-9223372036854775808"],"p":0.0}';
  expect(stringify(parse(s))).toEqual(s);
  expect(() => parse('["integer","123"]')).toThrow();
});
test("byte selection at the 128-bit boundary", () => {
  const hi = 1n << 128n;
  const result = run({
    program: { kind: "integer", lo: hi - 255n, hi },
    seed: 2150673648304792818n,
    budget: 1,
  });
  expect(result.trace[0].draws).toEqual([hi - 85n]);
});
test("propagates falsification and refuses unsupported predicates", () => {
  expect(() =>
    hegel.test(
      (tc) => {
        if (!tc.draw(gs.booleans())) throw Error("false");
      },
      { seed: 0n },
    ),
  ).toThrow("false");
  expect(() => run({ program: { kind: "integer", lo: 0n, hi: 4n, fail_at: 1 }, seed: 0n })).toThrow(
    "unsupported",
  );
});
