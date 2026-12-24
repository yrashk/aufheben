import { choicesOf, encode } from "./blob.js";
import { ipv4, ipv6 } from "./addresses.js";
import { execute, replay, replayOutcome, type TestCase } from "./index.js";
import * as gs from "./generators.js";
import { bits, real } from "./floats.js";
type Program =
  | { kind: "streams"; steps: (["clone" | "boolean", number] | ["int", number, bigint?, bigint?])[];
      lo: bigint; hi: bigint; shrink?: boolean; fail_at?: bigint; fail_through?: bigint }
  | { kind: "counted" | "counted-sum"; shrink?: boolean; lo: bigint; hi: bigint; sized?: boolean; multiple_of?: bigint;
      fail_at?: bigint; fail_through?: bigint }
  | {
      kind: "characters";
      codec: string;
      min_codepoint: number;
      max_codepoint: number;
      include_characters: string;
      exclude_characters: string;
    }
  | { kind: "float"; fail_at?: number; fail_through?: number; lo_open?: boolean; hi_open?: boolean; lo?: number; hi?: number; width: 32 | 64 }
  | {
      kind: "binary" | "text";
      minimum: number;
      maximum: number;
      alphabet?: string;
    }
  | { kind: "tree"; lo: bigint; hi: bigint; depth: number; leaves: number }
  | { kind: "ipv4"; base?: number; prefix?: number }
  | { kind: "ipv6"; mixed: boolean }
  | { kind: "tuple"; parts: Program[]; fail_at?: unknown[]; fail_through?: unknown[] }
  | { kind: "branch"; parts: Program[] }
  | { kind: "sequence"; element: Program; minimum: number; maximum: number }
  | { kind: "constant"; value: unknown }
  | { kind: "sample" | "permutation"; values: unknown[] }
  | {
      kind: "subsequence" | "dict";
      values: string[];
      minimum: number;
      maximum: number;
    }
  | { kind: "dependent" | "flatmap"; lo: bigint; hi: bigint }
  | {
      kind: "unique" | "set";
      lo: bigint;
      hi: bigint;
      minimum: number;
      maximum: number;
    }
  | {
      kind: "filter";
      lo: bigint;
      hi: bigint;
      divisor: number;
      suppress_filter?: boolean;
    }
  | { kind: "boolean" }
  | {
      kind: "list";
      lo: bigint;
      hi: bigint;
      minimum: number;
      maximum: number;
      fail_at?: bigint;
      fail_through?: bigint;
    }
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
type Request = { op?: "run"; seed: bigint; budget?: number; program: Program };

function compile(p: Program): gs.Generator<unknown> {
  const bounds = (p: { lo: bigint; hi: bigint }) =>
    gs.bigIntegers({ minValue: p.lo, maxValue: p.hi });
  const sizes = (p: { minimum: number; maximum: number }) => ({
    minSize: p.minimum,
    maxSize: p.maximum,
  });
  switch (p.kind) {
    case "streams":
    case "counted":
    case "counted-sum":
      throw Error("these draws require a top-level callback");
    case "float": {
      const gen = gs.floats({
        width: p.width,
        [p.lo_open ? "minValueExclusive" : "minValue"]: p.lo === undefined ? undefined : Number(p.lo),
        [p.hi_open ? "maxValueExclusive" : "maxValue"]: p.hi === undefined ? undefined : Number(p.hi),
      });
      return {
        doDraw(tc) {
          const x = tc.draw(gen),
            node = tc.nodes.at(-1)!;
          const raw = Number.isNaN(x) && node.type === "float" ? node.value.bits : bits(x);
          return ["f64", raw.toString(16).padStart(16, "0")];
        },
      };
    }
    case "characters":
      return gs.characters({
        codec: p.codec,
        minCodepoint: p.min_codepoint,
        maxCodepoint: p.max_codepoint,
        includeCharacters: p.include_characters,
        excludeCharacters: p.exclude_characters,
      });
    case "binary":
      return gs.binary(sizes(p));
    case "text":
      // The Python oracle short-circuits an empty alphabet before drawing.
      if (p.alphabet === "" && p.minimum === 0) return gs.just("");
      return gs.text({ ...sizes(p), alphabet: p.alphabet });
    case "tree":
      return gs.recursive<unknown>(bounds(p), (child) => gs.tuples(child, child), {
        maxDepth: p.depth,
        maxLeaves: p.leaves,
      });
    case "ipv4":
      return p.base === undefined
        ? gs.ipAddresses({ version: 4 })
        : { doDraw: (tc) => ipv4(tc, p.base, p.prefix) };
    case "ipv6":
      return {
        doDraw: (tc) =>
          p.mixed && tc.integer(0n, 1n) === 0n ? ipv4(tc) : ipv6(tc).toString(16).padStart(32, "0"),
      };
    case "constant":
      return gs.just(p.value);
    case "boolean":
      return gs.booleans();
    case "weighted":
      return gs.weightedBooleans(p.p);
    case "integer":
      return bounds(p);
    case "affine":
      return {
        schema: { type: "affine" },
        doDraw: (tc) => p.scale! * tc.draw(bounds(p)) + p.offset!,
      };
    case "sample":
      return gs.sampledFrom(p.values);
    case "branch":
      return gs.oneOf(...p.parts.map(compile));
    case "tuple":
      return gs.tuples(...p.parts.map(compile));
    case "sequence":
      return gs.arrays(compile(p.element), sizes(p));
    case "list":
      return gs.arrays(bounds(p), sizes(p));
    case "unique":
      return gs.arrays(bounds(p), { ...sizes(p), unique: true });
    case "set":
      return gs
        .sets(bounds(p), sizes(p))
        .map((xs) => ["set", [...xs].sort((a, b) => Number(a - b))]);
    case "filter":
      return bounds(p).filter((x) => x % BigInt(p.divisor) !== 0n);
    case "flatmap":
      return bounds(p).flatMap((n) =>
        gs.arrays(gs.booleans(), { minSize: Number(n), maxSize: Number(n) }).map((xs) => [n, xs]),
      );
    case "permutation":
      return gs.permutations(p.values);
    case "subsequence":
      return gs.subsequences(p.values, sizes(p));
    case "dict":
      return {
        schema: { type: "dict" },
        doDraw(tc) {
          const left = p.values.slice(),
            entries: [string, boolean][] = [];
          while (left.length && tc.more(p.minimum, p.maximum, entries.length)) {
            const [key] = left.splice(tc.index(left.length), 1);
            entries.push([key, tc.draw(gs.booleans())]);
          }
          return Object.fromEntries(entries);
        },
      };
    case "dependent":
      return {
        doDraw(tc) {
          const source = bounds(p),
            a = tc.draw(source),
            b = tc.draw(source);
          const [lo, hi] = a < b ? [a, b] : [b, a];
          const c = tc.draw({
            schema: { type: "integer" },
            doDraw: (t) => t.integer(lo, hi, true),
          });
          return [a, b, c];
        },
      };
    case "uuid":
      return {
        doDraw(tc) {
          if (p.allow_nil && tc.boolean(0.1)) return "0".repeat(32);
          return tc.draw(gs.uuids({ version: p.version || undefined })).replaceAll("-", "");
        },
      };
  }
}
function supportedCounted(p: Extract<Program, { kind: "counted" | "counted-sum" }>, maximum: bigint) {
  return p.lo === 0n && p.hi >= 0n && p.hi <= maximum && (p.multiple_of ?? 1n) > 0n;
}
export function supported(p: Program): boolean {
  if (p.kind === "streams") return true;
  if (p.kind === "counted-sum") return (p.shrink === false || (p.shrink === true && (p.fail_at === 0n || (p.fail_at === 1n && p.hi <= 10n)))) && p.fail_at !== undefined && supportedCounted(p, 65n);
  if (p.kind === "counted")
    return supportedCounted(p, 65n);
  if (p.kind === "float") return true;
  if (p.kind === "characters" || p.kind === "text" || p.kind === "binary") return true;
  if (p.kind === "tree" || p.kind === "ipv4" || p.kind === "ipv6") return true;
  if (p.kind === "tuple" || p.kind === "branch") return p.parts.every(supported);
  if (p.kind === "sequence") return supported(p.element);
  if (
    [
      "constant",
      "sample",
      "permutation",
      "subsequence",
      "dict",
      "dependent",
      "flatmap",
      "filter",
      "unique",
      "set",
    ].includes(p.kind)
  )
    return true;
  if (p.kind === "list") return p.fail_at === undefined || ((p.minimum < p.maximum || p.minimum === 2 && p.maximum === 2) && p.lo === 0n);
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
  if (p.kind === "counted" || p.kind === "counted-sum") {
    const divisor = p.multiple_of ?? 1n;
    const lower = p.fail_at ?? 0n;
    return (tc: TestCase) => {
      const suffix = tc.drawCounted(Number(p.hi), { sized: p.sized });
      const n = BigInt(suffix.length);
      record([n, ...suffix]);
      const value = p.kind === "counted-sum" ? suffix.reduce((a, b) => a + b, 0n) : n;
      tc.assume(value % divisor === 0n);
      if (p.fail_at !== undefined && value >= lower && value <= (p.fail_through ?? value)) throw failure;
    };
  }
  if (p.kind === "streams") return (tc: TestCase) => {
    tc.shrinkChildren = p.shrink ?? false;
    const streams = [tc], draws: (bigint | boolean)[] = [];
    record(draws);
    let sum = 0n;
    for (const [op, source, lo, hi] of p.steps) {
      const stream = streams[source];
      if (op === "clone") {
        streams.push(stream.clone());
        continue;
      }
      if (op !== "int" && op !== "boolean") throw Error("unsupported stream step");
      const value = op === "int"
        ? stream.draw(gs.bigIntegers({minValue: BigInt(lo ?? p.lo), maxValue: BigInt(hi ?? p.hi)}))
        : stream.draw(gs.booleans());
      draws.push(value);
      sum += BigInt(value);
    }
    if (p.fail_at !== undefined && sum >= p.fail_at && sum <= (p.fail_through ?? sum)) throw failure;
  };
  const gen = compile(p);
  return (tc: TestCase) => {
    const x = tc.draw(gen);
    record(x);
    if (p.kind === "list" && p.fail_at !== undefined && Array.isArray(x)) {
      const sum = x.reduce((total, v) => total + v, 0n);
      if (sum >= p.fail_at && sum <= (p.fail_through ?? sum)) throw failure;
    }
    if ((p.kind === "integer" || p.kind === "affine") && typeof x === "bigint") {
      if (p.even_only) tc.assume(x % 2n === 0n);
      if (p.multiple_of) tc.assume(x % p.multiple_of === 0n);
      if (p.fail_at !== undefined && x >= p.fail_at && x <= (p.fail_through ?? x)) throw failure;
    }
  };
}
function eventDraws(program: Program, value: unknown) {
  const separate = program.kind === "streams" || program.kind === "dependent" || (program.kind === "counted" || program.kind === "counted-sum");
  return separate && Array.isArray(value) ? value : [value];
}
export function replayEvent(program: Program, blob: string) {
  let draws: unknown[] = [];
  const observePass =
    (program.kind === "streams" || (program.kind === "counted" || program.kind === "counted-sum") || program.kind === "list" || program.kind === "integer" || program.kind === "affine") && program.fail_at !== undefined;
  const evaluate = observePass ? replayOutcome : replay;
  const out = evaluate(
    property(program, (x) => (draws = eventDraws(program, x))),
    blob,
  );
  if (out.verdict !== "pass" && (out.verdict !== "fail" || out.error !== failure))
    throw new Error("Invalid replay");
  return { phase: "final", draws, verdict: out.verdict, choice_nodes: out.tc.nodes };
}
// Mixed numeric comparisons keep bigint exact. NaN propagates through
// reached leaves, including when it occurs inside a nested product.
function productOrder(a: unknown, b: unknown): number {
  if (Array.isArray(a) && a[0] === "f64") a = real(BigInt("0x" + a[1]));
  if (Array.isArray(a) && Array.isArray(b)) {
    for (let i = 0; i < Math.min(a.length, b.length); ++i) {
      const order = productOrder(a[i], b[i]);
      if (order !== 0) return order;
    }
    return a.length - b.length;
  }
  function numeric(x: unknown) {
    if (typeof x === "bigint" || typeof x === "boolean") return BigInt(x);
    if (typeof x === "number") return x;
    throw Error("unsupported tuple comparison");
  }
  const x = numeric(a), y = numeric(b);
  if (Number.isNaN(x) || Number.isNaN(y)) return NaN;
  return x < y ? -1 : x > y ? 1 : 0;
}

export function dispatch(request: Request | { op: "replay"; program: Program; blob: string }) {
  if (request.op === undefined || request.op === "run") return run(request);
  if (request.op !== "replay") throw new Error("unsupported operation");
  const { program, blob } = request;
  if ((program.kind === "counted" || program.kind === "counted-sum") && !supportedCounted(program, BigInt(Number.MAX_SAFE_INTEGER)))
    throw Error("unsupported replay");
  if (program.kind === "streams" || (program.kind === "counted" || program.kind === "counted-sum") || program.kind === "list" || program.kind === "integer" || program.kind === "affine") {
    const event = replayEvent(program, blob);
    return { event, blob: encode(choicesOf(event.choice_nodes)) };
  }
  if (!["tuple", "tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float"].includes(program.kind) || !supported(program))
    throw new Error("unsupported operation");
  const gen = compile(program);
  const draws: unknown[] = [];
  const out = replayOutcome((tc) => {
    const value = tc.draw(gen);
    draws.push(value);
    if (program.kind === "float" && program.fail_at !== undefined) {
      const x = real(BigInt("0x" + (value as string[])[1]));
      if (!(program.fail_at <= x && (program.fail_through === undefined || x <= program.fail_through)))
        return;
    }
    if (program.kind === "tuple" && program.fail_at !== undefined &&
        (!(productOrder(value, program.fail_at) >= 0) ||
         (program.fail_through !== undefined && !(productOrder(value, program.fail_through) <= 0))))
      return;
    throw failure;
  }, blob);
  if (out.verdict === "fail" && out.error !== failure) throw out.error;
  if (out.verdict !== "fail" && out.verdict !== "pass") throw Error("incomplete replay");
  return {
    event: { phase: "final", draws, verdict: out.verdict, choice_nodes: out.tc.nodes },
    blob: encode(choicesOf(out.tc.nodes)),
  };
}
export function run({ seed, budget = 32, program }: Request) {
  if (!supported(program)) throw new Error("unsupported program");
  const trace: unknown[] = [];
  let draws: unknown[] = [];
  const result = execute(
    property(program, (x) => (draws = eventDraws(program, x))),
    { seed, testCases: budget, shrinkCounted: program.kind !== "counted-sum" || program.shrink === true },
    (out, phase, accepted) => {
      if (out.verdict === "fail" && out.error !== failure) throw out.error;
      if (phase === "generate" && program.kind === "counted-sum" && program.shrink &&
          program.fail_at === 1n && out.verdict === "fail" &&
          (draws[1] === 0n || (program.multiple_of ?? 1n) !== 1n))
        throw Error("unsupported sum prefix");
      trace.push({
        phase,
        draws: out.verdict === "interrupted" && program.kind !== "streams"
          ? (program.kind === "counted" || program.kind === "counted-sum") ? out.tc.nodes.map(node => node.value) : []
          : draws,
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
    if (v?.type === "float" && typeof v.value?.bits === "bigint") {
      const wire = (n: bigint) => {
        const x = real(n);
        if (!Number.isFinite(x) || Object.is(x, -0)) return ["float", n];
        const s = String(x);
        return rawJSON(/^-?\d+$/.test(s) ? s + ".0" : s);
      };
      return {
        ...v,
        value: wire(v.value.bits),
        constraints: {
          ...v.constraints,
          min_value: wire(bits(v.constraints.min_value)),
          max_value: wire(bits(v.constraints.max_value)),
        },
      };
    }
    if (v instanceof Uint8Array) return ["bytes", Buffer.from(v).toString("base64")];
    if (typeof v === "bigint")
      return v <= -(1n << 63n) || v >= 1n << 63n ? ["integer", String(v)] : rawJSON(String(v));
    if (key === "p" && Number.isInteger(v)) return rawJSON(v + ".0");
    return v;
  });
}
