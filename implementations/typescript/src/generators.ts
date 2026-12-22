import { formatIPv6, ipv4, ipv6 } from "./addresses.js";
import type { Generator, TestCase } from "./index.js";
import { recursiveValue } from "./recursive.js";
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
  flatMap<U>(next: (x: T) => Generator<U>) {
    return new BasicGenerator({ type: "flatmap" }, (tc) => tc.draw(next(tc.draw(this))));
  }
  filter(predicate: (x: T) => boolean) {
    return new BasicGenerator({ type: "filter" }, (tc) => {
      for (let i = 0; i < 3; i++) {
        const x = tc.span("attempt", () => tc.draw(this));
        if (predicate(x)) return x;
      }
      return tc.interrupt();
    });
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
  const gen = bigIntegers({
    minValue: BigInt(minValue),
    maxValue: BigInt(maxValue),
  });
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
    {
      type: "list",
      elements: element.schema,
      min_size: min,
      max_size: max,
      unique: !!keys.length,
    },
    (tc) => {
      const values: T[] = [],
        sets = keys.map(() => new Set<unknown>());
      let rejected = 0;
      for (;;) {
        const stop = rejected > Math.max(3, 2 * values.length);
        if (stop && values.length < min) tc.interrupt();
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
export type { Generator };
export function just<T>(value: T) {
  return new BasicGenerator({ type: "constant" }, () => value);
}
export function none() {
  return just(null);
}
export function sampledFrom<T>(elements: readonly T[]) {
  if (!elements.length) throw Error("sampledFrom requires at least one element");
  return new BasicGenerator({ type: "sample" }, (tc) => elements[tc.index(elements.length)]);
}
export function oneOf<T>(...generators: Generator<T>[]) {
  if (!generators.length) throw Error("oneOf requires at least one generator");
  return new BasicGenerator({ type: "one_of", generators: generators.map((g) => g.schema) }, (tc) =>
    tc.draw(generators[tc.index(generators.length)]),
  );
}
export function tuples<T extends unknown[]>(...elements: { [K in keyof T]: Generator<T[K]> }) {
  return new BasicGenerator(
    { type: "tuple", elements: elements.map((g) => g.schema) },
    (tc) => elements.map((g) => tc.draw(g)) as T,
  );
}
export function sets<T>(
  element: Generator<T>,
  options: Omit<ArrayOptions<T>, "unique" | "uniqueBy"> = {},
) {
  return arrays(element, { ...options, unique: true }).map((xs) => new Set(xs));
}
export function permutations<T>(values: readonly T[]) {
  return new BasicGenerator({ type: "permutation" }, (tc) => {
    const left = [...values],
      result: T[] = [];
    while (left.length) result.push(...left.splice(tc.index(left.length), 1));
    return result;
  });
}
export function subsequences<T>(
  values: readonly T[],
  { minSize = 0, maxSize = values.length } = {},
) {
  if (minSize < 0 || minSize > maxSize || maxSize > values.length)
    throw Error("invalid subsequence size");
  return new BasicGenerator({ type: "subsequence" }, (tc) => {
    const left = values.map((_, i) => i),
      picked: number[] = [];
    while (left.length && tc.more(minSize, maxSize, picked.length))
      picked.push(...left.splice(tc.index(left.length), 1));
    return picked.sort((a, b) => a - b).map((i) => values[i]);
  });
}
export interface IpAddressOptions {
  version?: 4 | 6;
}
export function ipAddresses({ version }: IpAddressOptions = {}): BasicGenerator<string> {
  const v4 = new BasicGenerator({ type: "ip_address", version: 4 }, (tc) => ipv4(tc));
  const v6 = new BasicGenerator({ type: "ip_address", version: 6 }, (tc) => formatIPv6(ipv6(tc)));
  return version === 4 ? v4 : version === 6 ? v6 : oneOf(v4, v6);
}

export interface RecursiveOptions {
  maxDepth?: number;
  maxLeaves?: number;
}
export function recursive<T>(
  leaf: Generator<T>,
  extend: (child: BasicGenerator<T>) => Generator<T>,
  { maxDepth = 32, maxLeaves = 100 }: RecursiveOptions = {},
) {
  for (const [name, x, min] of [
    ["maxDepth", maxDepth, 0],
    ["maxLeaves", maxLeaves, 1],
  ] as const) {
    if (!Number.isSafeInteger(x) || x < min)
      throw Error(name + " must be an integer >= " + min + ", got " + x);
  }
  const schema = { type: "recursive" };
  return new BasicGenerator<T>(schema, (tc) =>
    recursiveValue(
      tc,
      leaf,
      (next) => {
        const child = new BasicGenerator<T>(schema, next);
        return tc.draw(extend(child));
      },
      maxDepth,
      maxLeaves,
    ),
  );
}
export function composite<T>(fn: (tc: TestCase) => T) {
  return new BasicGenerator({ type: "composite" }, fn);
}

import {
  bytes,
  strings,
  type TextOptions,
  type BinaryOptions,
  type CharacterFilterOptions,
} from "./strings.js";
export type { TextOptions, BinaryOptions, CharacterFilterOptions };
export type CharacterOptions = CharacterFilterOptions;
export function binary(opts: BinaryOptions = {}) {
  const spec = bytes(opts);
  return new BasicGenerator({ type: "bytes", ...spec.constraints }, (tc) =>
    tc.sized("bytes", spec),
  );
}
export function text(opts: TextOptions = {}) {
  const spec = strings(opts);
  return new BasicGenerator({ type: "string", ...spec.constraints }, (tc) => {
    if (spec.constraints.intervals.length) return tc.sized("string", spec);
    if (spec.constraints.max_size === 0) return "";
    throw RangeError("No valid characters in the specified range.");
  });
}
export function characters(opts: CharacterOptions = {}) {
  return text({ ...opts, minSize: 1, maxSize: 1 });
}

import { distribution, type FloatOptions } from "./floats.js";
export type { FloatOptions };
export function floats(options: FloatOptions = {}) {
  const spec = distribution(options);
  return new BasicGenerator(spec.schema, (tc) => {
    const value = tc.float(spec);
    // The Node frontend canonicalizes NaNs at the public draw boundary.
    // Keep the original payload on the choice tape.
    return Number.isNaN(value) ? Number.NaN : value;
  });
}
