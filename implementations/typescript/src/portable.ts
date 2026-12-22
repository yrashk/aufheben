import { test, type TestCase } from "./index.js";
import * as gs from "./generators.js";
type Program =
  | { kind: "boolean" }
  | { kind: "integer"; lo: bigint; hi: bigint }
  | { kind: "weighted"; p: number }
  | { kind: "uuid"; version: 0 | 1 | 2 | 3 | 4 | 5; allow_nil: boolean };
type Request = { seed: bigint; budget?: number; program: Program };

function draw(tc: TestCase, p: Program) {
  switch (p.kind) {
    case "integer":
      return tc.draw(gs.bigIntegers({ minValue: p.lo, maxValue: p.hi }));
    case "weighted":
      return tc.draw(gs.weightedBooleans(p.p));
    case "boolean":
      return tc.draw(gs.booleans());
    case "uuid":
      if (p.allow_nil && tc.boolean(0.1)) return "0".repeat(32);
      return tc.draw(gs.uuids({ version: p.version || undefined })).replaceAll("-", "");
  }
}
export function supported(p: Program) {
  const keys: Record<string, string> = {
    integer: "hi,kind,lo",
    boolean: "kind",
    weighted: "kind,p",
    uuid: "allow_nil,kind,version",
  };
  return Object.keys(p).sort().join(",") === keys[p.kind];
}
export function run({ seed, budget = 32, program }: Request) {
  if (!supported(program)) throw new Error("unsupported program");
  const trace: unknown[] = [];
  test(
    (tc) => {
      const value = draw(tc, program);
      trace.push({ phase: "generate", draws: [value], verdict: "pass", choice_nodes: tc.nodes });
    },
    { seed, testCases: budget },
  );
  return { trace, result: { status: "pass" } };
}
// Recover the original decimal token before Number rounding can leak into a seed.
export function parse(line: string, decode = true) {
  return JSON.parse(line, (key, x, context?: { source?: string }) => {
    if (decode && Array.isArray(x) && x.length === 2 && x[0] === "integer") {
      const n = BigInt(x[1]);
      if (n.toString() !== x[1] || (n > -(1n << 63n) && n < 1n << 63n))
        throw new Error("invalid integer tag");
      return n;
    }
    if (!decode && typeof x === "number" && context?.source) {
      if (/^-?\d+$/.test(context.source)) return BigInt(context.source);
      return x;
    }
    if (
      typeof x === "number" &&
      context?.source &&
      /^-?\d+$/.test(context.source) &&
      (["seed", "lo", "hi"].includes(key) || !Number.isSafeInteger(x))
    )
      return BigInt(context.source);
    return x;
  });
}
const { rawJSON } = JSON as JSON & { rawJSON: (s: string) => unknown };
export function stringify(x: unknown) {
  return JSON.stringify(x, (key, v) => {
    if (typeof v === "bigint")
      return v <= -(1n << 63n) || v >= 1n << 63n ? ["integer", String(v)] : rawJSON(String(v));
    if (key === "p" && Number.isInteger(v)) return rawJSON(v + ".0");
    return v;
  });
}
