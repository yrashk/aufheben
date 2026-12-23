import { expect, test } from "vitest";
import { encode } from "../dist/blob.js";
import { dispatch } from "../dist/portable.js";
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

test("a wide count domain can replay a short suffix and tighten its bound", () => {
  const blob = encode([2n, 1n, 33n]);
  expect(blob).toBe("AXicY2YAAi5GIMEEoRghlCIAAlUASQ==");
  const out = replay((tc) => {
    const xs = tc.drawCounted(66, { sized: true });
    if (xs.length === 2) throw Error("unexpected pair");
  }, blob);
  expect(out.error).toMatchObject({ message: "unexpected pair" });
  expect(out.tc.nodes.map((node) => node.constraints.max_value)).toEqual([66n, 33n, 33n]);
  const program = { kind: "counted", lo: 0n, hi: 66n, sized: true, fail_at: 2n } as const;
  const restore = (hi: bigint, fail_at = 2n) =>
    dispatch({ op: "replay", program: { ...program, hi, fail_at }, blob });
  expect(restore(66n)).toMatchObject({ blob, event: { verdict: "fail", draws: [2n, 1n, 33n] } });
  expect(restore(66n, 3n)).toMatchObject({ blob, event: { verdict: "pass" } });
  expect(() => restore(65n)).toThrow(/invalid integer choice/);
  expect(restore(BigInt(Number.MAX_SAFE_INTEGER))).toMatchObject({ blob });
  expect(() => restore(2n ** 53n)).toThrow(/unsupported replay/);
  expect(() => dispatch({ program, seed: 0n })).toThrow(/unsupported program/);
});

test("a large count with no suffix is rejected before allocation", () => {
  const huge = Number.MAX_SAFE_INTEGER;
  expect(() => replay((tc) => tc.drawCounted(huge), encode([BigInt(huge)]))).toThrow(
    /truncated counted suffix/,
  );
  expect(() => replay((tc) => tc.drawCounted(huge + 1), encode([0n]))).toThrow(
    /safe count bound/,
  );
});

test("the quantity and spare price do not change the total", () => {
  const blob = encode([2n, 3n, 4n, 8n]);
  const program = { kind: "counted-sum", lo: 0n, hi: 8n, sized: true, fail_at: 7n } as const;
  const replayTotal = (fail_at: bigint) =>
    dispatch({ op: "replay", program: { ...program, fail_at }, blob });
  expect(replayTotal(7n)).toMatchObject({
    event: { verdict: "fail", draws: [2n, 3n, 4n] },
    blob: encode([2n, 3n, 4n]),
  });
  expect(replayTotal(8n)).toMatchObject({ event: { verdict: "pass" } });
  expect(() => dispatch({ program, seed: 0n })).toThrow(/unsupported program/);
});

test("generation keeps the first failing total", () => {
  const program = { kind: "counted-sum", lo: 0n, hi: 10n, fail_at: 13n, shrink: false } as const;
  const packet = [3n, 7n, 3n, 3n];
  expect(dispatch({ program, seed: 275n, budget: 1 })).toMatchObject({
    result: { status: "fail", draws: packet, blob: encode(packet) },
    trace: ["generate", ...Array(4).fill("unreported"), "final"].map(phase => ({ phase, draws: packet })),
  });
  expect(dispatch({ program: { ...program, sized: true }, seed: 275n, budget: 1 }))
    .toMatchObject({ result: { status: "pass" } });
});
