import { execute, replay, type TestCase } from "./index.js";
import * as gs from "./generators.js";
type Program =
  | { kind: "boolean" }
  | { kind: "list"; lo: bigint; hi: bigint; minimum: number; maximum: number; fail_at?: bigint }
  | {
      kind: "integer" | "affine";
      lo: bigint;
      hi: bigint;
      scale?: bigint;
      offset?: bigint;
      fail_at?: bigint;
      fail_through?: bigint;
      multiple_of?: bigint;
      even_only?: boolean;
      suppress_filter?: boolean;
    }
  | { kind: "weighted"; p: number }
  | { kind: "uuid"; version: 0 | 1 | 2 | 3 | 4 | 5; allow_nil: boolean };
type Request = { seed: bigint; budget?: number; program: Program };

function draw(tc: TestCase, p: Program) {
  switch (p.kind) {
    case "list":
      return tc.draw(
        gs.arrays(gs.bigIntegers({ minValue: p.lo, maxValue: p.hi }), {
          minSize: p.minimum,
          maxSize: p.maximum,
        }),
      );
    case "affine":
      return p.scale! * tc.draw(gs.bigIntegers({ minValue: p.lo, maxValue: p.hi })) + p.offset!;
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
  if (p.kind === "list") return p.fail_at === undefined || (p.minimum === 0 && p.lo === 0n);
  if (p.kind === "integer" || p.kind === "affine") {
    const allowed = [
      "kind",
      "lo",
      "hi",
      "even_only",
      "multiple_of",
      "fail_at",
      "fail_through",
      "suppress_filter",
    ];
    if (p.kind === "affine") allowed.push("scale", "offset");
    return Object.keys(p).every((k) => allowed.includes(k));
  }
  const keys: Record<string, string> = {
    integer: "hi,kind,lo",
    boolean: "kind",
    weighted: "kind,p",
    uuid: "allow_nil,kind,version",
  };
  return Object.keys(p).sort().join(",") === keys[p.kind];
}
const failure = Symbol("property failure");
function property(p: Program, record: (value: unknown) => void) {
  return (tc: TestCase) => {
    const x = draw(tc, p);
    record(x);
    if (
      p.kind === "list" &&
      p.fail_at !== undefined &&
      Array.isArray(x) &&
      x.reduce((sum, v) => sum + v, 0n) >= p.fail_at
    )
      throw failure;
    if ((p.kind === "integer" || p.kind === "affine") && typeof x === "bigint") {
      if (p.even_only) tc.assume(x % 2n === 0n);
      if (p.multiple_of) tc.assume(x % p.multiple_of === 0n);
      if (p.fail_at !== undefined && x >= p.fail_at && x <= (p.fail_through ?? x)) throw failure;
    }
  };
}
export function replayEvent(program: Program, blob: string) {
  let draws: unknown[] = [];
  const out = replay(
    property(program, (x) => (draws = [x])),
    blob,
  );
  if (out.error !== failure) throw out.error;
  return { phase: "final", draws, verdict: "fail", choice_nodes: out.tc.nodes };
}
export function run({ seed, budget = 32, program }: Request) {
  if (!supported(program)) throw new Error("unsupported program");
  const trace: unknown[] = [];
  let draws: unknown[] = [];
  const result = execute(
    property(program, (x) => (draws = [x])),
    { seed, testCases: budget },
    (out, phase, accepted) => {
      if (out.verdict === "fail" && out.error !== failure) throw out.error;
      trace.push({
        phase,
        draws: out.verdict === "interrupted" ? [] : draws,
        verdict: out.verdict,
        choice_nodes: phase === "unreported" ? null : out.tc.nodes,
        accepted,
      });
    },
    "suppress_filter" in program && program.suppress_filter,
  );
  return {
    trace,
    result: result.status === "fail" ? { status: "fail", draws, blob: result.blob } : result,
  };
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
      (["seed", "lo", "hi", "scale", "offset", "fail_at", "fail_through", "multiple_of"].includes(
        key,
      ) ||
        !Number.isSafeInteger(x))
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
