import { Stream } from "./stream.js";
import { randomBytes } from "node:crypto";

export interface Generator<T> {
  doDraw(tc: TestCase): T;
}
export const Database = { disabled: { kind: "disabled" } } as const;
export interface Settings {
  database?: typeof Database.disabled;
  seed?: number | bigint | null;
  testCases?: number;
}
export class TestCase {
  private rng: Stream | null;
  readonly nodes: unknown[] = [];
  constructor(rng: Stream | null) {
    this.rng = rng;
  }
  draw<T>(generator: Generator<T>): T {
    return generator.doDraw(this);
  }
  integer(lo: bigint, hi: bigint) {
    const value = this.rng ? this.rng.integer(lo, hi) : lo > 0n ? lo : hi < 0n ? hi : 0n;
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
    const value = forced
      ? p === 1
      : this.rng !== null && this.rng.word() < BigInt(Math.floor(p * 2 ** 64));
    this.nodes.push({ type: "boolean", value, was_forced: forced, constraints: { p } });
    return value;
  }
}
export function test(fn: (tc: TestCase) => void, settings: Settings = {}) {
  const budget = settings.testCases ?? 100;
  if (!Number.isSafeInteger(budget) || budget < 0) throw new RangeError("invalid testCases");
  const seed = settings.seed ?? randomBytes(8).readBigUInt64LE();
  if (typeof seed === "number" && !Number.isSafeInteger(seed))
    throw new RangeError("use bigint for large seeds");
  const stream = Stream.seeded(BigInt(seed));
  for (let i = 0; i < budget; i++) {
    const tc = new TestCase(i === 0 && budget > 1 ? null : stream.spawn());
    fn(tc);
    if (!tc.nodes.length) break;
  }
}
