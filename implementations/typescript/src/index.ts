import { shrinkCounted, type Counted } from "./counted.js";
import { real, type distribution } from "./floats.js";
import { Stream } from "./stream.js";
import { randomBytes } from "node:crypto";
import { choicesOf, decode, encode, type Choice } from "./blob.js";
import { mutate, key, type Span } from "./mutation.js";
import { shrinkList } from "./list-shrink.js";
import { shrinkClones } from "./clones.js";
import { shrink } from "./shrink.js";

export interface Generator<T> {
  readonly schema?: Record<string, unknown>;
  doDraw(tc: TestCase): T;
}
export const Database = { disabled: { kind: "disabled" } } as const;
export enum HealthCheck {
  FilterTooMuch = "filter_too_much",
}
export interface Settings {
  shrinkCounted?: boolean;
  suppressHealthCheck?: HealthCheck[];
  derandomize?: boolean;
  database?: typeof Database.disabled;
  seed?: number | bigint | null;
  testCases?: number;
}
class Interrupted extends Error {}
function label(schema: Record<string, unknown> | undefined): string {
  if (!schema) return "custom";
  const kind = String(schema.type);
  if (kind === "list") return kind + "(" + label(schema.elements as Record<string, unknown>) + ")";
  if (kind === "tuple" || kind === "one_of") {
    const children = (schema.elements ?? schema.generators) as Record<string, unknown>[];
    return kind + "(" + children.map(label).join(",") + ")";
  }
  return kind;
}
class Rejected extends Error {}
class InvalidReplay extends Error {}
type ChildSpan = [string, number, number, false];
// The portable observation format records the direct and primitive
// generator labels as unsigned decimal strings.
const childLabels: Record<string, string[]> = {
  integer: ["12151622342271564127", "4292566895643532246"],
  boolean: ["11831254163728645249", "14264759746430117512"],
};
export type Node =
  | { type: "clone"; value: Node[]; constraints: {spans: ChildSpan[]}; was_forced: false }
  | {
      type: "float";
      value: { bits: bigint };
      constraints: Record<string, unknown>;
      was_forced: false;
    }
  | {
      type: "bytes" | "string";
      value: string | Uint8Array;
      constraints: Record<string, unknown>;
      was_forced: false;
    }
  | {
      type: "integer";
      value: bigint;
      was_forced: false;
      constraints: {
        min_value: bigint;
        max_value: bigint;
        weights: null;
        shrink_towards: number;
      };
    }
  | {
      type: "boolean";
      value: boolean;
      was_forced: boolean;
      constraints: { p: number };
    };
export class TestCase {
  shrinkChildren = true;
  private childSpans: ChildSpan[] = [];
  private depth = 0;
  /** Give a child its own choice cursor while reserving a parent tape slot. */
  clone(): TestCase {
    if (this.depth >= 100) this.interrupt();
    const record = this.tape?.[this.nodes.length];
    let choices: Choice[] | undefined;
    if (typeof record === "object" && "clone" in record) choices = record.clone;
    else if (record !== undefined || (this.tape && !this.rng))
      throw new InvalidReplay("expected a child stream");
    const child = new TestCase(this.rng?.branch() ?? null, choices, this.replaying);
    child.depth = this.depth + 1;
    this.nodes.push({ type: "clone", value: child.nodes, was_forced: false,
      constraints: { spans: child.childSpans } });
    return child;
  }
  counted?: Counted;
  listMin = 0;
  listMax?: number;
  readonly spans = new Map<string, Span[]>();
  span<T>(label: string, fn: () => T) {
    const group = this.spans.get(label) ?? [];
    this.spans.set(label, group);
    const slot: Span = [this.nodes.length, 0];
    group.push(slot);
    try {
      return fn();
    } finally {
      slot[1] = this.nodes.length;
      if (this.depth)
        for (const id of childLabels[label] ?? [])
          this.childSpans.push([id, slot[0], slot[1], false]);
    }
  }
  readonly nodes: Node[] = [];
  constructor(
    private rng: Stream | null,
    private tape?: Choice[],
    private replaying = false,
  ) {}
  draw<T>(generator: Generator<T>): T {
    const kind = generator.schema?.type;
    if (
      kind === "list" &&
      !this.spans.size &&
      (Number(generator.schema?.min_size) === 2 || Number(generator.schema?.min_size) < Number(generator.schema?.max_size)) &&
      !generator.schema?.unique
    ) {
      this.listMin = Number(generator.schema?.min_size);
      this.listMax = Number(generator.schema?.max_size);
    }
    if (!kind) return generator.doDraw(this);
    return this.span(label(generator.schema), () =>
      kind === "integer" || kind === "boolean"
        ? this.span("raw-" + kind, () => generator.doDraw(this))
        : generator.doDraw(this),
    );
  }
  /** One integer count and a suffix. Shrinking assumes a count-only predicate. */
  drawCounted(hi: number, { sized = false } = {}): bigint[] {
    if (!Number.isSafeInteger(hi) || hi < 0 || this.nodes.length || (!this.replaying && hi > 65)) {
      if (this.replaying) throw new InvalidReplay("expected an initial nonnegative safe count bound");
      throw new RangeError("expected an initial count bounded by 0..65");
    }
    this.counted = { hi, sized };
    const draw = (max: bigint) => this.draw({
      schema: { type: "integer" },
      doDraw: (tc) => tc.integer(0n, max),
    });
    const n = draw(BigInt(hi));
    // The domain can be wide even when the recorded suffix is short.
    // Check the choices actually available before allocating from an untrusted count.
    if (this.replaying && (!this.tape || n > BigInt(this.tape.length - this.nodes.length)))
      throw new InvalidReplay("truncated counted suffix");
    const bound = sized && n ? BigInt(hi) / n : BigInt(hi);
    return Array.from({ length: Number(n) }, () => draw(bound));
  }
  assume(condition: boolean) {
    if (!condition) this.reject();
  }
  reject(): never {
    throw new Rejected();
  }
  targetSize(limit: number) {
    return this.span("raw-integer", () => {
      const hi = BigInt(limit),
        n = hi - 1n;
      const prefix = this.tape?.[this.nodes.length];
      let value = 2n;
      if (prefix !== undefined) {
        if (typeof prefix === "bigint" && prefix >= 2n && prefix <= hi) value = prefix;
        else if (!this.rng) throw new InvalidReplay("invalid recursion target");
        else value = hi < 3n ? hi : 3n;
      } else if (this.rng) {
        const x = this.rng.word() * n,
          m = 1n << 64n;
        value += (x + (x % m > m - n ? (this.rng.word() * n) >> 64n : 0n)) >> 64n;
      } else if (this.tape) throw new InvalidReplay("missing recursion target");
      this.nodes.push({
        type: "integer",
        value,
        was_forced: false,
        constraints: {
          min_value: 2n,
          max_value: hi,
          weights: null,
          shrink_towards: 0,
        },
      });
      return Number(value);
    });
  }
  // Forced tree stops take one slot even if the tape ends there.
  forcedTreeStop(p: number) {
    this.nodes.push({ type: "boolean", value: false, was_forced: true, constraints: { p } });
    return false;
  }
  reprice(suggested: boolean, forced: boolean) {
    return this.span("raw-boolean", () => {
      if (forced) return this.forcedTreeStop(0.5);
      const prefix = this.tape?.[this.nodes.length];
      if (this.tape && !this.rng && typeof prefix !== "boolean")
        throw new InvalidReplay("invalid recursion retry");
      const value = prefix !== undefined ? prefix !== false : this.rng !== null && suggested;
      this.nodes.push({
        type: "boolean",
        value,
        was_forced: forced,
        constraints: { p: 0.5 },
      });
      return value;
    });
  }
  sized<T extends string | Uint8Array>(
    type: "bytes" | "string",
    spec: {
      constraints: Record<string, unknown>;
      sample: (r: Stream | null) => T;
      valid: (x: unknown) => x is T;
    },
  ): T {
    const prefix = this.tape?.[this.nodes.length];
    if (this.tape && !this.rng && !spec.valid(prefix))
      throw new InvalidReplay("invalid " + type + " choice");
    const value = spec.valid(prefix) ? prefix : spec.sample(this.rng);
    this.nodes.push({
      type,
      value: value instanceof Uint8Array ? value.slice() : value,
      constraints: spec.constraints,
      was_forced: false,
    });
    return value;
  }
  float(spec: ReturnType<typeof distribution>) {
    const prefix = this.tape?.[this.nodes.length];
    const valid = typeof prefix === "object" && "bits" in prefix && spec.valid(real(prefix.bits));
    if (this.tape && !this.rng && !valid) throw new InvalidReplay("invalid float choice");
    const raw = valid ? prefix.bits : spec.sample(this.rng);
    this.nodes.push({
      type: "float",
      value: { bits: raw },
      constraints: spec.constraints,
      was_forced: false,
    });
    return spec.project(raw);
  }
  interrupt(): never {
    throw new Interrupted();
  }
  index(length: number) {
    return this.span("raw-integer", () => Number(this.integer(0n, BigInt(length - 1))));
  }
  integer(lo: bigint, hi: bigint, dependent = false) {
    let value =
      this.tape && (!this.rng || this.nodes.length < this.tape.length)
        ? this.tape[this.nodes.length]
        : this.rng
          ? this.rng.integer(lo, hi)
          : lo > 0n
            ? lo
            : hi < 0n
              ? hi
              : 0n;
    if (this.rng && this.tape && (typeof value !== "bigint" || value < lo || value > hi)) {
      const center = lo > 0n ? lo : hi < 0n ? hi : 0n;
      value = dependent ? center : center < hi ? center + 1n : center > lo ? center - 1n : center;
    }
    if (typeof value !== "bigint" || value < lo || value > hi)
      throw new InvalidReplay("invalid integer choice");
    this.nodes.push({
      type: "integer",
      value,
      was_forced: false,
      constraints: {
        min_value: lo,
        max_value: hi,
        weights: null,
        shrink_towards: 0,
      },
    });
    return value;
  }
  more(min: number, max: number, count: number, stop = false) {
    if (min === max) return count < min;
    const q = 1 - 1 / (2 + Math.min(Math.max(min, 5), (max - min) / 2));
    return this.boolean(q, stop || count >= max ? false : count < min ? true : undefined, true);
  }
  boolean(p: number, required?: boolean, collection = false) {
    const expected = required ?? (p === 0 || p === 1 ? p === 1 : undefined);
    const forced = expected !== undefined;
    const prefix = this.tape?.[this.nodes.length];
    const value =
      this.tape && !this.rng && !(this.replaying && collection && forced)
        ? prefix
        : (expected ??
          (prefix !== undefined
            ? prefix !== false
            : this.rng !== null &&
              (collection ? this.rng.coin(p) : this.rng.word() < BigInt(Math.floor(p * 2 ** 64)))));
    if (typeof value !== "boolean" || (forced && value !== expected))
      throw new InvalidReplay("invalid boolean choice");
    this.nodes.push({
      type: "boolean",
      value,
      was_forced: forced,
      constraints: { p },
    });
    return value;
  }
}
type Property = (tc: TestCase) => void;
type Outcome =
  | { tc: TestCase; verdict: "pass" | "reject" | "interrupted" }
  | { tc: TestCase; verdict: "fail"; error: unknown };
type Observer = (
  outcome: Outcome,
  phase: "generate" | "unreported" | "shrink" | "final",
  accepted?: boolean,
) => void;
function invoke(fn: Property, rng: Stream | null, tape?: Choice[], partial = false, replaying = false): Outcome {
  const tc = new TestCase(rng, tape, replaying);
  let result: Outcome;
  try {
    fn(tc);
    result = { tc, verdict: "pass" };
  } catch (error) {
    if (error instanceof Interrupted) return { tc, verdict: "interrupted" };
    if (error instanceof InvalidReplay && partial && (tc.nodes.length === tape?.length || tc.nodes.some(n => n.type === "clone")))
      return { tc, verdict: "interrupted" };
    if (error instanceof InvalidReplay) throw error;
    result = error instanceof Rejected ? { tc, verdict: "reject" } : { tc, verdict: "fail", error };
  }
  if (!replaying && !rng && tape && tc.nodes.length !== tape.length)
    throw new InvalidReplay("unused replay choices");
  return result;
}
/** @internal Expose the callback result before the public failure check. */
export function replayOutcome(fn: Property, blob: string) {
  return invoke(fn, null, decode(blob), false, true);
}
export function replay(fn: Property, blob: string) {
  const outcome = replayOutcome(fn, blob);
  if (outcome.verdict !== "fail")
    throw new InvalidReplay(
      "reproduceFailure: the supplied failure blob did not reproduce a failure",
    );
  return outcome;
}
export function execute(
  fn: Property,
  settings: Settings = {},
  observe?: Observer,
  suppressFilter = false,
) {
  const budget = settings.testCases ?? 100;
  if (!Number.isSafeInteger(budget) || budget < 0) throw new RangeError("invalid testCases");
  const seed = settings.seed ?? (settings.derandomize ? 0n : randomBytes(8).readBigUInt64LE());
  if (typeof seed === "number" && !Number.isSafeInteger(seed))
    throw new RangeError("use bigint for large seeds");
  const stream = Stream.seeded(BigInt(seed));
  let valid = 0,
    invalid = 0;
  const seen = new Set<string>();
  let proposals: Iterator<Choice[]> | undefined;
  while (valid < budget) {
    const prefix = proposals?.next().value as Choice[] | undefined;
    const outcome = invoke(fn, valid + invalid === 0 && budget > 1 ? null : stream.spawn(), prefix);
    observe?.(outcome, "generate");
    const nodes = outcome.tc.nodes;
    const choices = choicesOf(nodes);
    seen.add(key(choices));
    if (outcome.verdict === "fail") {
      const first = nodes[0];
      let tape = choices;
      const max = outcome.tc.listMax;
      const pair =
        max === 2 && outcome.tc.listMin === 2 && nodes.length === 2 &&
        nodes.every(n => n.type === "integer" && n.constraints.min_value === 0n);
      const list = pair || (max !== undefined &&
        nodes.length >= 3 &&
        nodes.length % 2 === 1 &&
        nodes.every((n, i) =>
          i % 2
            ? n.type === "integer" && n.constraints.min_value === 0n
            : n.type === "boolean" && n.value === i < nodes.length - 1,
        ));
      const branched = nodes.some(n => n.type === "clone");
      if (branched || outcome.tc.counted || list || (nodes.length === 1 && first.type === "integer")) {
        const keepCounted = outcome.tc.counted && settings.shrinkCounted === false;
        const confirmations = keepCounted || (branched && !outcome.tc.shrinkChildren) ? 4 : 5;
        for (let i = 0; i < confirmations; i++) {
          const confirmation = invoke(fn, null, tape);
          observe?.(confirmation, "unreported");
          if (confirmation.verdict !== "fail") throw Error("failure did not reproduce");
        }
        const evaluate = (choices: Choice[], eligible: boolean, partial = false) => {
          let trial: Outcome;
          try {
            trial = invoke(fn, null, choices, partial);
          } catch (error) {
            if (error instanceof InvalidReplay) return false;
            throw error;
          }
          const fails = trial.verdict === "fail";
          observe?.(trial, "shrink", eligible && fails);
          return fails;
        };
        const element = nodes[1];
        if (branched) {
          if (outcome.tc.shrinkChildren) tape = shrinkClones(nodes, evaluate);
        } else if (outcome.tc.counted && tape.length === Number(first.value) + 1) {
          if (!keepCounted) tape = shrinkCounted(tape.map(Number), outcome.tc.counted, stream, evaluate);
        } else if (list && element.type === "integer") {
          const xs = nodes.flatMap((n) => (n.type === "integer" ? [n.value] : []));
          tape = shrinkList(xs, element.constraints.max_value, outcome.tc.listMin, max, stream, evaluate);
        } else if (first.type === "integer") {
          const { min_value, max_value } = first.constraints;
          tape = [
            shrink(first.value, min_value, max_value, (x, eligible) =>
              evaluate([x], eligible && !(min_value === 0n && first.value <= 10n && x === 0n))),
          ];
        }
      }
      const blob = encode(tape);
      const final = replay(fn, blob);
      observe?.(final, "final");
      return { status: "fail", blob, error: final.error } as const;
    }
    if (outcome.verdict === "reject" || outcome.verdict === "interrupted") {
      invalid++;
      if (valid < 10 && invalid >= 50 && !suppressFilter)
        return { status: "health_check", check: "filter_too_much" } as const;
      if (invalid > 458 + 100 * valid) return { status: valid ? "pass" : "unsatisfiable" } as const;
    } else {
      valid++;
      if (prefix === undefined && valid >= 10) proposals = mutate(outcome.tc, stream, seen);
    }
    if (!nodes.length) break;
  }
  return { status: "pass" } as const;
}
export function test(fn: Property, settings: Settings = {}) {
  const result = execute(
    fn,
    settings,
    undefined,
    settings.suppressHealthCheck?.includes(HealthCheck.FilterTooMuch),
  );
  if (result.status === "fail") throw result.error;
  if (result.status !== "pass")
    throw Error(result.status === "health_check" ? "FilterTooMuch" : "Unsatisfiable");
}
export class Hegel {
  private options: Settings = {};
  private blobs: string[] = [];
  constructor(private fn: Property) {}
  settings(s: Settings) {
    this.options = s;
    return this;
  }
  reproduceFailure(blob: string) {
    this.blobs.push(blob);
    return this;
  }
  runSync() {
    if (!this.blobs.length) return test(this.fn, this.options);
    const errors: unknown[] = [];
    for (const blob of this.blobs) {
      const result = invoke(this.fn, null, decode(blob), false, true);
      if (result.verdict === "fail") errors.push(result.error);
    }
    if (!errors.length)
      throw new InvalidReplay(
        "reproduceFailure: the supplied failure blob did not reproduce a failure",
      );
    if (errors.length === 1) throw errors[0];
    throw new AggregateError(
      errors,
      "Property-based test failed with " + errors.length + " distinct failures.",
    );
  }
}
