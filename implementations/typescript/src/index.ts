import { Stream } from "./stream.js";
import { randomBytes } from "node:crypto";
import { decode, encode, type Choice } from "./blob.js";
import { shrink } from "./shrink.js";

export interface Generator<T> {
  doDraw(tc: TestCase): T;
}
export const Database = { disabled: { kind: "disabled" } } as const;
export interface Settings {
  database?: typeof Database.disabled;
  seed?: number | bigint | null;
  testCases?: number;
}
class Rejected extends Error {}
class InvalidReplay extends Error {}
type Node =
  | {
      type: "integer";
      value: bigint;
      was_forced: false;
      constraints: { min_value: bigint; max_value: bigint; weights: null; shrink_towards: number };
    }
  | { type: "boolean"; value: boolean; was_forced: boolean; constraints: { p: number } };
export class TestCase {
  readonly nodes: Node[] = [];
  constructor(
    private rng: Stream | null,
    private tape?: Choice[],
  ) {}
  draw<T>(generator: Generator<T>): T {
    return generator.doDraw(this);
  }
  assume(condition: boolean) {
    if (!condition) this.reject();
  }
  reject(): never {
    throw new Rejected();
  }
  integer(lo: bigint, hi: bigint) {
    const value = this.tape
      ? this.tape[this.nodes.length]
      : this.rng
        ? this.rng.integer(lo, hi)
        : lo > 0n
          ? lo
          : hi < 0n
            ? hi
            : 0n;
    if (typeof value !== "bigint" || value < lo || value > hi)
      throw new InvalidReplay("invalid integer choice");
    this.nodes.push({
      type: "integer",
      value,
      was_forced: false,
      constraints: { min_value: lo, max_value: hi, weights: null, shrink_towards: 0 },
    });
    return value;
  }
  boolean(p: number) {
    const forced = p === 0 || p === 1;
    const value = this.tape
      ? this.tape[this.nodes.length]
      : forced
        ? p === 1
        : this.rng !== null && this.rng.word() < BigInt(Math.floor(p * 2 ** 64));
    if (typeof value !== "boolean" || (forced && value !== (p === 1)))
      throw new InvalidReplay("invalid boolean choice");
    this.nodes.push({ type: "boolean", value, was_forced: forced, constraints: { p } });
    return value;
  }
}
type Property = (tc: TestCase) => void;
type Outcome =
  { tc: TestCase; verdict: "pass" | "reject" } | { tc: TestCase; verdict: "fail"; error: unknown };
type Observer = (
  outcome: Outcome,
  phase: "generate" | "unreported" | "shrink" | "final",
  accepted?: boolean,
) => void;
function invoke(fn: Property, rng: Stream | null, tape?: Choice[]): Outcome {
  const tc = new TestCase(rng, tape);
  let result: Outcome;
  try {
    fn(tc);
    result = { tc, verdict: "pass" };
  } catch (error) {
    if (error instanceof InvalidReplay) throw error;
    result = error instanceof Rejected ? { tc, verdict: "reject" } : { tc, verdict: "fail", error };
  }
  if (tape && tc.nodes.length !== tape.length) throw new InvalidReplay("unused replay choices");
  return result;
}
export function replay(fn: Property, blob: string) {
  const outcome = invoke(fn, null, decode(blob));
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
  const seed = settings.seed ?? randomBytes(8).readBigUInt64LE();
  if (typeof seed === "number" && !Number.isSafeInteger(seed))
    throw new RangeError("use bigint for large seeds");
  const stream = Stream.seeded(BigInt(seed));
  let valid = 0,
    invalid = 0;
  while (valid < budget) {
    const outcome = invoke(fn, valid + invalid === 0 && budget > 1 ? null : stream.spawn());
    observe?.(outcome, "generate");
    const nodes = outcome.tc.nodes;
    if (outcome.verdict === "fail") {
      const first = nodes[0];
      let tape = nodes.map((n) => n.value);
      if (nodes.length === 1 && first.type === "integer") {
        for (let i = 0; i < 5; i++) {
          const confirmation = invoke(fn, null, tape);
          observe?.(confirmation, "unreported");
          if (confirmation.verdict !== "fail") throw Error("failure did not reproduce");
        }
        const { min_value, max_value } = first.constraints;
        const best = shrink(first.value, min_value, max_value, (x, eligible) => {
          let trial: Outcome;
          try {
            trial = invoke(fn, null, [x]);
          } catch (error) {
            if (error instanceof InvalidReplay) return false;
            throw error;
          }
          const fails = trial.verdict === "fail";
          observe?.(trial, "shrink", eligible && fails);
          return fails;
        });
        tape = [best];
      }
      const blob = encode(tape);
      const final = replay(fn, blob);
      observe?.(final, "final");
      return { status: "fail", blob, error: final.error } as const;
    }
    if (outcome.verdict === "reject") {
      invalid++;
      if (valid < 10 && invalid >= 50 && !suppressFilter)
        return { status: "health_check", check: "filter_too_much" } as const;
      if (invalid > 458 + 100 * valid) return { status: valid ? "pass" : "unsatisfiable" } as const;
    } else valid++;
    if (!nodes.length) break;
  }
  return { status: "pass" } as const;
}
export function test(fn: Property, settings: Settings = {}) {
  const result = execute(fn, settings);
  if (result.status === "fail") throw result.error;
  if (result.status !== "pass")
    throw Error(result.status === "health_check" ? result.check : result.status);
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
      const result = invoke(this.fn, null, decode(blob));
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
