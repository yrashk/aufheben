import { expect, test } from "vitest";
import { execute, replay, type TestCase } from "@hegeldev/hegel";

test("discover the first failing count after rejection and replay its suffix", () => {
  const failure = new Error("multiple of three");
  const check = (tc: TestCase) => {
    const xs = tc.drawCounted(6, { sized: true });
    tc.assume(xs.length % 3 === 0);
    if (xs.length) throw failure;
  };
  const result = execute(check, { seed: 55n, testCases: 32 });
  if (result.status !== "fail") throw Error("expected failure");
  const out = replay(check, result.blob);
  expect(out.error).toBe(failure);
  expect(out.tc.nodes.map((n) => n.value)).toEqual([3n, 0n, 0n, 0n]);
  expect(out.tc.nodes[1].constraints.max_value).toBe(2n);
  expect(() =>
    replay((tc) => {
      tc.drawCounted(6);
    }, result.blob),
  ).toThrow(/did not reproduce/);
});

test("reduce repeated elements before accepting the empty suffix", () => {
  let calls = 0;
  const accepted: unknown[][] = [];
  execute(
    (tc) => {
      calls++;
      tc.drawCounted(11);
      throw Error("all counts fail");
    },
    { seed: 16n, testCases: 1 },
    (out, phase, improved) => {
      if (phase === "shrink" && improved)
        accepted.push(out.tc.nodes.map((n) => n.value));
    },
  );
  expect(calls).toBe(74);
  expect(accepted.map((xs) => xs[0])).toEqual([11n, 11n, 11n, 0n]);
});
