import { test, expect } from "vitest";
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";
import { parse, stringify, run, dispatch } from "../dist/portable.js";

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
  expect(() =>
    run({ program: { kind: "integer", lo: 0n, hi: 4n, unsupported_predicate: 1 }, seed: 0n }),
  ).toThrow("unsupported");
});

test("shrinks through the byte boundary before replaying the final example", () => {
  const calls: number[] = [];
  expect(() =>
    hegel.test(
      (tc) => {
        const value = tc.draw(gs.integers({ minValue: 0, maxValue: 1023 }));
        calls.push(value);
        if (value >= 132) throw Error("failed at " + value);
      },
      { seed: 2416530330386447361n, testCases: 1 },
    ),
  ).toThrow("failed at 132");
  expect(calls[9]).toBe(131);
  expect(calls.at(-1)).toBe(132);
});
test("replays reference blobs and detects a fixed property", () => {
  const blob = "AAEAAAAACgIAAACEAA==";
  const seen: number[] = [];
  const runner = new hegel.Hegel((tc) => {
    const x = tc.draw(gs.integers({ minValue: 0, maxValue: 1023 }));
    seen.push(x);
    if (x >= 132) throw Error("replayed " + x);
  });
  expect(() => runner.reproduceFailure(blob).runSync()).toThrow("replayed 132");
  expect(seen).toEqual([132]);
  expect(() =>
    new hegel.Hegel((tc) => {
      tc.draw(gs.integers());
    })
      .reproduceFailure(blob)
      .runSync(),
  ).toThrow("did not reproduce");
});
test("rejects malformed, mistyped and out-of-range choices but allows an early failure", () => {
  const blob = "AAEAAAAACgIAAACEAA==";
  const check = (fn: (tc: hegel.TestCase) => void, b = blob) =>
    new hegel.Hegel(fn).reproduceFailure(b).runSync();
  expect(() => check(() => {}, blob.slice(0, -4))).toThrow("truncated");
  expect(() =>
    check((tc) => {
      tc.draw(gs.booleans());
    }),
  ).toThrow("invalid boolean");
  expect(() =>
    check((tc) => {
      tc.draw(gs.integers({ maxValue: 131 }));
    }),
  ).toThrow("invalid integer");
  expect(() => check(() => {})).toThrow("did not reproduce");
  expect(() => check(() => { throw new Error("early failure"); })).toThrow("early failure");
});

test("reduces a sum to a singleton and replays the reference tape", () => {
  const seen: number[][] = [];
  const property = (tc: hegel.TestCase) => {
    const xs = tc.draw(gs.arrays(gs.integers({ minValue: 0, maxValue: 9 }), { maxSize: 6 }));
    seen.push(xs);
    if (xs.reduce((a, b) => a + b, 0) >= 7) throw Error("sum");
  };
  expect(() => hegel.test(property, { seed: 42n, testCases: 32 })).toThrow("sum");
  expect(seen.at(-1)).toEqual([7]);
  seen.length = 0;
  expect(() =>
    new hegel.Hegel(property).reproduceFailure("AAMAAAABAQAKAQAAAAcBAA==").runSync(),
  ).toThrow("sum");
  expect(seen).toEqual([[7]]);
});
test("fixed and variable array choices respect their size bounds", () => {
  hegel.test(
    (tc) => {
      const min = tc.draw(gs.integers({ minValue: 0, maxValue: 16 }));
      const max = min + tc.draw(gs.integers({ minValue: 0, maxValue: 32 }));
      const values = tc.draw(gs.arrays(gs.booleans(), { minSize: min, maxSize: max }));
      expect(values.length >= min && values.length <= max).toBe(true);
    },
    { seed: 23n, testCases: 100 },
  );
});
test("equal results retain distinct selection paths", () => {
  const gen = gs.oneOf(
    gs.just(3),
    gs.integers({ minValue: 3, maxValue: 3 }),
    gs.sampledFrom([3, 3, 3]),
  );
  const seen = new Set<bigint>();
  hegel.test(
    (tc) => {
      expect(tc.draw(gen)).toBe(3);
      const [selector, ...rest] = tc.nodes;
      seen.add(selector.value);
      expect(rest.length).toBe(selector.value === 0n ? 0 : 1);
      if (selector.value === 1n) expect(rest[0].value).toBe(3n);
    },
    { seed: 42n, testCases: 32 },
  );
  expect(seen).toEqual(new Set([0n, 1n, 2n]));
});

test("fixed pairs shrink to a two-integer tape", () => {
  const pair = gs.arrays(gs.integers({ minValue: 0, maxValue: 9 }), { minSize: 2, maxSize: 2 });
  const seen: number[][] = [];
  const property = (tc: hegel.TestCase) => {
    const xs = tc.draw(pair);
    seen.push(xs);
    if (xs[0] + xs[1] >= 12) throw Error("pair sum");
  };
  for (let seed = 1n; seed <= 16n; seed++) {
    expect(() => hegel.test(property, { seed, testCases: 128 })).toThrow("pair sum");
    expect(seen.at(-1)).toEqual([3, 9]);
  }
  seen.length = 0;
  expect(() =>
    new hegel.Hegel(property).reproduceFailure("AAIAAAAACgEAAAADAAoBAAAACQ==").runSync(),
  ).toThrow("pair sum");
  expect(seen).toEqual([[3, 9]]);
});

test("list sum windows include both endpoints in generation, shrinking and replay", () => {
  const program = {
    kind: "list", lo: 0n, hi: 5n, minimum: 2, maximum: 2, fail_at: 3n, fail_through: 5n,
  } as const;
  const { trace, result } = run({ seed: 15n, budget: 12, program });
  expect(trace).toHaveLength(24);
  expect(trace[1]).toMatchObject({ draws: [[2n, 4n]], verdict: "pass" });
  expect(trace[5]).toMatchObject({ draws: [[0n, 5n]], verdict: "fail" });
  expect(trace[21]).toMatchObject({ draws: [[3n, 3n]], verdict: "pass" });
  expect(result).toMatchObject({ status: "fail", draws: [[0n, 3n]] });
  const replay = { op: "replay", program, blob: result.blob } as const;
  expect(dispatch(replay)).toMatchObject({ event: { verdict: "fail" } });
  expect(dispatch({ ...replay, program: { ...program, fail_at: 1n, fail_through: 2n } }))
    .toMatchObject({ event: { verdict: "pass" } });
});

test("sorting a pair does not promote deletion probes", () => {
  const { trace } = run({
    seed: 8802065995614469676n,
    budget: 3,
    program: { kind: "list", lo: 0n, hi: 9n, minimum: 2, maximum: 2, fail_at: 7n },
  });
  expect(trace).toHaveLength(37);
  expect(trace[33].draws).toEqual([[0n, 1n]]);
  for (const event of trace.slice(34, 36)) {
    expect(event).toMatchObject({
      phase: "shrink", verdict: "interrupted", draws: [], accepted: false,
      choice_nodes: [{ value: 7n }],
    });
  }
  expect(trace[36].draws).toEqual([[0n, 7n]]);
});

test("distinct cuts can exhaust the same required list prefix", () => {
  for (const fail_at of [1n, 2n]) {
    const { trace, result } = run({
      seed: 1451875n,
      budget: 1,
      program: { kind: "list", lo: 0n, hi: 2n, minimum: 3, maximum: 4, fail_at },
    });
    expect(trace).toHaveLength(fail_at === 1n ? 58 : 63);
    for (const event of trace.slice(36, 39)) {
      expect(event).toMatchObject({
        phase: "shrink", verdict: "interrupted", draws: [], accepted: false,
        choice_nodes: [true, 0n, true, 2n, true].map((value) => ({ value })),
      });
    }
    expect(result).toMatchObject({ status: "fail", draws: [[0n, 0n, fail_at]] });
  }
});

test("list probes after deletion and passing replay", () => {
  const program = { kind: "list" as const, minimum: 3, maximum: 5, lo: 0n, hi: 3n, fail_at: 9n };
  const { trace } = run({ seed: 1451900n, budget: 3, program });
  expect(trace).toHaveLength(198);
  expect(trace[130]).toMatchObject({ accepted: true });
  expect(trace.slice(131, 137)).toMatchObject(
    [[3,0,3],[3,1,3],[3,3,0],[3,3,1],[3,3,2],[1,1,1]].map(xs => ({ draws: [xs.map(BigInt)] })),
  );
  const blob = "AXicY2dgYGBkZOBiBNLMWBgMAAQZADk=";
  expect(dispatch({ op: "replay", program: { ...program, fail_at: 10n }, blob }))
    .toMatchObject({ event: { verdict: "pass", draws: [[3n, 3n, 3n]] } });
});

test("wide integer replay distinguishes pass from an invalid tape or rejected draw", () => {
  const program = { kind: "integer" as const, lo: 0n, hi: 1n << 127n, fail_at: 1n, fail_through: 1n };
  const blob = "AXicY2QAAi5BBgzQwAAAA3cAnQ==";
  expect(dispatch({ op: "replay", program, blob })).toMatchObject({
    event: { phase: "final", verdict: "pass", draws: [program.hi] },
    blob,
  });
  expect(() => dispatch({ op: "replay", program, blob: "AA==" })).toThrow();
  expect(() => dispatch({ op: "replay", program: { ...program, multiple_of: 3n }, blob })).toThrow();
});
