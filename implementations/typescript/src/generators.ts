import type { Generator, TestCase } from "./index.js";
import { mask } from "./stream.js";
class BasicGenerator<T> implements Generator<T> {
  readonly schema: Record<string, unknown>;
  readonly doDraw: (tc: TestCase) => T;
  constructor(schema: Record<string, unknown>, draw: (tc: TestCase) => T) {
    this.schema = schema;
    this.doDraw = draw;
  }
  map<U>(transform: (x: T) => U): BasicGenerator<U> {
    return new BasicGenerator(this.schema, (tc) => transform(this.doDraw(tc)));
  }
  filter(predicate: (x: T) => boolean): Generator<T> {
    return {
      doDraw: (tc) => {
        for (let i = 0; i < 3; i++) {
          const x = tc.draw(this);
          if (predicate(x)) return x;
        }
        return tc.reject();
      },
    };
  }
  asBasic() {
    return this;
  }
  get label() {
    return { name: "hegel." + this.schema.type, parts: [] };
  }
}
export interface IntegerOptions {
  minValue?: number;
  maxValue?: number;
}
export interface BigIntegerOptions {
  minValue?: bigint;
  maxValue?: bigint;
}
export function bigIntegers({
  minValue,
  maxValue,
}: BigIntegerOptions = {}): BasicGenerator<bigint> {
  const limit = 1n << 127n;
  const lo =
    minValue ?? (maxValue !== undefined && maxValue < -1n ? maxValue - limit + 1n : -limit);
  const hi =
    maxValue ?? (minValue !== undefined && minValue > 0n ? minValue + limit - 1n : limit - 1n);
  if (lo > hi) throw new Error("Cannot have maxValue < minValue");
  return new BasicGenerator({ type: "integer", min_value: lo, max_value: hi }, (tc) =>
    tc.integer(lo, hi),
  );
}
export function integers({
  minValue = Number.MIN_SAFE_INTEGER,
  maxValue = Number.MAX_SAFE_INTEGER,
}: IntegerOptions = {}): BasicGenerator<number> {
  if (!Number.isSafeInteger(minValue) || !Number.isSafeInteger(maxValue))
    throw new Error(
      "integers() bounds must be within Number.MIN_SAFE_INTEGER..Number.MAX_SAFE_INTEGER. Use bigIntegers() for larger ranges.",
    );
  const gen = bigIntegers({ minValue: BigInt(minValue), maxValue: BigInt(maxValue) });
  return new BasicGenerator(gen.schema, (tc) => Number(gen.doDraw(tc)));
}
export function weightedBooleans(p: number): BasicGenerator<boolean> {
  if (typeof p !== "number" || !(p >= 0 && p <= 1))
    throw new Error("weightedBooleans(p) requires p between 0 and 1, got " + p);
  return new BasicGenerator({ type: "boolean", p }, (tc) => tc.boolean(p));
}
export function booleans() {
  return weightedBooleans(0.5);
}
export interface UuidOptions {
  version?: 1 | 2 | 3 | 4 | 5;
}
export function uuids({ version }: UuidOptions = {}): BasicGenerator<string> {
  if (version !== undefined && ![1, 2, 3, 4, 5].includes(version))
    throw new Error("UUID version must be between 1 and 5, got " + version);
  return new BasicGenerator(version ? { type: "uuid", version } : { type: "uuid" }, (tc) => {
    let hi = tc.integer(0n, mask),
      lo = tc.integer(0n, mask);
    if (version !== undefined) {
      hi = (hi & ~0xf000n) | (BigInt(version) << 12n);
      lo = (lo & ((1n << 62n) - 1n)) | (1n << 63n);
    } else if (!(hi | lo)) lo = 1n;
    const s = ((hi << 64n) | lo).toString(16).padStart(32, "0");
    return [s.slice(0, 8), s.slice(8, 12), s.slice(12, 16), s.slice(16, 20), s.slice(20)].join("-");
  });
}
export interface ArrayOptions<T> {
  minSize?: number;
  maxSize?: number;
  unique?: boolean;
  uniqueBy?: ((x: T) => unknown) | readonly ((x: T) => unknown)[];
}
export function arrays<T>(
  element: Generator<T>,
  options: ArrayOptions<T> = {},
): BasicGenerator<T[]> {
  const { minSize: min = 0, maxSize: max = Number.MAX_SAFE_INTEGER, unique, uniqueBy } = options;
  if (!Number.isSafeInteger(min) || !Number.isSafeInteger(max) || min < 0 || max < min)
    throw Error("invalid array size bounds");
  if (unique && uniqueBy) throw Error("Cannot pass both unique and uniqueBy");
  const keys = unique
    ? [(v: T) => v]
    : typeof uniqueBy === "function"
      ? [uniqueBy]
      : (uniqueBy ?? []);
  if (uniqueBy && (!keys.length || !keys.every((k) => typeof k === "function")))
    throw Error("uniqueBy must be a function or a non-empty array of functions");
  return new BasicGenerator(
    { type: "list", elements: element.schema, min_size: min, max_size: max, unique: !!keys.length },
    (tc) => {
      const values: T[] = [],
        sets = keys.map(() => new Set<unknown>());
      let rejected = 0;
      for (;;) {
        const stop = rejected > Math.max(3, 2 * values.length);
        if (stop && values.length < min) tc.reject();
        if (!tc.more(min, max, values.length, stop)) return values;
        const x = tc.draw(element);
        const ids = keys.map((k) => k(x));
        if (ids.some((id, i) => sets[i].has(id))) {
          rejected++;
          continue;
        }
        ids.forEach((id, i) => sets[i].add(id));
        values.push(x);
      }
    },
  );
}
