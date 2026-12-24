export interface FloatOptions {
  /**
   * The precision of the values: 64 (the default) for any double, 32 for
   * values exactly representable as a 32-bit float (`Math.fround(x) === x`).
   * With width 32, the bounds must be exactly representable too.
   */
  width?: 32 | 64;
  /** The inclusive lower bound. Not together with `minValueExclusive`. */
  minValue?: number;
  /** The inclusive upper bound. Not together with `maxValueExclusive`. */
  maxValue?: number;
  /** A lower bound that is itself excluded: every value is above it. */
  minValueExclusive?: number;
  /** An upper bound that is itself excluded: every value is below it. */
  maxValueExclusive?: number;
  allowNan?: boolean;
  allowInfinity?: boolean;
  /**
   * Whether subnormal ("denormalised") values may be drawn. By default they
   * are whenever the bounds admit any; pass `false` when the code under test
   * may run with flush-to-zero floating point, where a subnormal input
   * silently becomes zero.
   */
  allowSubnormal?: boolean;
}

function subnormalDefault(min: number | undefined, max: number | undefined, normal: number) {
  if (min !== undefined && max !== undefined) {
    if (min === max) return -normal < min && min < normal;
    return min < normal && max > -normal;
  }
  if (min !== undefined) return min < normal;
  if (max !== undefined) return max > -normal;
  return true;
}

import type { Stream } from "./stream.js";
const buf = new DataView(new ArrayBuffer(8));
const MASK = (1n << 52n) - 1n;
export function bits(x: number, narrow = false) {
  if (narrow) {
    buf.setFloat32(0, x);
    return BigInt(buf.getUint32(0));
  }
  buf.setFloat64(0, x);
  return buf.getBigUint64(0);
}
export function real(x: bigint, narrow = false) {
  if (narrow) {
    buf.setUint32(0, Number(x));
    return buf.getFloat32(0);
  }
  buf.setBigUint64(0, x);
  return buf.getFloat64(0);
}
const min = (a: bigint, b: bigint) => (a < b ? a : b),
  max = (a: bigint, b: bigint) => (a > b ? a : b);
const finite = Number.isFinite;
export function distribution(options: FloatOptions) {
  if (options?.minValue !== undefined && options.minValueExclusive !== undefined) {
    throw new Error("Cannot give both minValue and minValueExclusive");
  }
  if (options?.maxValue !== undefined && options.maxValueExclusive !== undefined) {
    throw new Error("Cannot give both maxValue and maxValueExclusive");
  }
  const excludeMin = options?.minValueExclusive !== undefined;
  const excludeMax = options?.maxValueExclusive !== undefined;
  const min = excludeMin ? options.minValueExclusive : options?.minValue;
  const max = excludeMax ? options.maxValueExclusive : options?.maxValue;
  const hasMin = min !== undefined;
  const hasMax = max !== undefined;
  const width = options?.width ?? 64;
  // NaN only when completely unbounded; infinity when at least one side is open
  const allowNan = options?.allowNan ?? (!hasMin && !hasMax);
  const allowInfinity = options?.allowInfinity ?? (!hasMin || !hasMax);

  const normal = width === 32 ? 2 ** -126 : 2 ** -1022;
  if (width !== 32 && width !== 64) throw RangeError("unsupported float width: " + width);
  const narrow = width === 32,
    e = narrow ? 127 : 1023,
    m = narrow ? 23 : 52;
  const tiny = 2 ** (1 - e - m),
    largest = narrow ? real(0x7f7fffffn, true) : Number.MAX_VALUE;
  function successor(x: number) {
    if (!x) return tiny;
    if (x === Infinity) return x;
    return real(bits(x, narrow) + (x < 0 ? -1n : 1n), narrow);
  }
  for (const [name, x] of [
    ["min_value", min],
    ["max_value", max],
  ] as const) {
    if (x !== undefined && (Number.isNaN(x) || (narrow && Math.fround(x) !== x)))
      throw RangeError(
        name + " (" + x + ") cannot be exactly represented as a float of width " + width,
      );
  }
  const low = excludeMin ? successor(min!) : (min ?? -Infinity);
  const high = excludeMax ? -successor(-max!) : (max ?? Infinity);
  if (low > high || (Object.is(low, 0) && Object.is(high, -0)) || (min === Infinity && excludeMin) || (max === -Infinity && excludeMax))
    throw RangeError("empty float interval");
  const allowSubnormal = options?.allowSubnormal ?? subnormalDefault(low, high, normal);
  if (allowSubnormal) {
    if (low >= normal) {
      throw new Error(
        `allowSubnormal is true, but ${excludeMin ? "minValueExclusive" : "minValue"} excludes ` +
          `all values below the smallest positive normal ${normal}`,
      );
    }
    if (high <= -normal) {
      throw new Error(
        `allowSubnormal is true, but ${excludeMax ? "maxValueExclusive" : "maxValue"} excludes ` +
          `all values above the smallest negative normal ${-normal}`,
      );
    }
  } else if (min !== undefined && max !== undefined) {
    const containsZero = min <= 0 && max >= 0;
    if (!containsZero && max < normal && min > -normal) {
      throw new Error(
        `allowSubnormal is false, but that leaves no ${width}-bit floating-point values in [${min}, ${max}]`,
      );
    }
  }

  const schema: Record<string, unknown> = {
    type: "float",
    width,
    allow_nan: allowNan,
    allow_infinity: allowInfinity,
    smallest_nonzero_magnitude: allowSubnormal
      ? width === 32
        ? 2 ** -149
        : Number.MIN_VALUE
      : normal,
  };

  if (hasMin) {
    schema["min_value"] = min;
    schema["exclude_min"] = excludeMin;
  }
  if (hasMax) {
    schema["max_value"] = max;
    schema["exclude_max"] = excludeMax;
  }
  const snm = allowSubnormal ? tiny : normal;
  function simplestPositive(a: number, b: number) {
    if (Math.ceil(a) <= b) return Math.ceil(a);
    const l = bits(a);
    let h = bits(b);
    while ((h & MASK) !== 0n && (h & (h - 1n)) >= l) h &= h - 1n;
    return real(h);
  }
  const simplest =
    low > 0
      ? simplestPositive(Math.max(low, snm), high)
      : high < 0
        ? -simplestPositive(Math.max(-high, snm), -low)
        : high === 0 ? high : 0;
  const constraints = {
    min_value: low,
    max_value: high,
    allow_nan: allowNan,
    allow_infinity: allowInfinity,
    smallest_nonzero_magnitude: snm,
  };
  function valid(x: number) {
    if (Number.isNaN(x)) return allowNan;
    if ((!finite(x) && !allowInfinity) || x < low || x > high) return false;
    if (x === 0) return Object.is(x, -0) ? !Object.is(low, 0) : !Object.is(high, -0);
    return Math.abs(x) >= snm;
  }
  function project(raw: bigint) {
    const x = real(raw);
    if (!narrow || !finite(x)) return x;
    const rounded = Math.fround(x);
    if (finite(rounded)) return rounded;
    const a = Math.max(low, -largest),
      b = Math.min(high, largest);
    let mapped = a + (b - a) * (Number(raw & MASK) / Number(MASK));
    if (mapped !== 0 && Math.abs(mapped) < snm) mapped = snm > b ? -snm : snm;
    // Take the endpoint's sign even on equality with zero.
    if (mapped <= a) mapped = a;
    if (mapped >= b) mapped = b;
    return Math.fround(mapped);
  }
  return {
    schema,
    constraints,
    valid,
    project,
    sample: (r: Stream | null) =>
      r
        ? sample(r, {
            e,
            m,
            narrow,
            normal,
            tiny,
            largest,
            snm,
            low,
            high,
            allowNan,
            valid,
            simplest,
            successor,
          })
        : bits(simplest),
  };
}
interface Params {
  e: number;
  m: number;
  narrow: boolean;
  normal: number;
  tiny: number;
  largest: number;
  snm: number;
  low: number;
  high: number;
  allowNan: boolean;
  valid: (x: number) => boolean;
  simplest: number;
  successor: (x: number) => number;
}
// Sample the unrounded binary64 choice first. In particular, never pass
// signaling NaNs through JS arithmetic before recording their payload.
function sample(
  r: Stream,
  {
    e,
    m,
    narrow,
    normal,
    tiny,
    largest,
    snm,
    low,
    high,
    allowNan,
    valid,
    simplest,
    successor,
  }: Params,
) {
  const flip = () => !!(r.word() >> 63n);
  function between(a: bigint, b: bigint) {
    const n = b - a + 1n,
      base = 1n << 64n,
      x = r.word() * n;
    return a + ((x + (x % base > base - n ? (r.word() * n) >> 64n : 0n)) >> 64n);
  }
  const int = (a: number, b: number) => Number(between(BigInt(a), BigInt(b)));
  function pick(...xs: number[]) {
    const choices = [...new Set(xs.filter(valid).map((x) => bits(x)))];
    if (choices.length) return real(choices[r.index(choices.length)]);
    return undefined;
  }
  function signed(magnitude: (a: number, b: number) => number | undefined) {
    const first = flip();
    for (const neg of [first, !first]) {
      const a = Math.max(snm, neg ? -high : low),
        b = Math.min(Number.MAX_VALUE, neg ? -low : high);
      if (a <= b) {
        const v = magnitude(a, b);
        if (v !== undefined) return neg ? -v : v;
      }
    }
    return undefined;
  }
  function band(start: number, end: number) {
    return signed((a, b) => {
      const l = bits(Math.max(start, a)),
        h = bits(Math.min(end, b));
      if (l <= h) {
        const base = between(l >> 52n, h >> 52n) << 52n;
        return real(between(max(l, base), min(h, base + MASK)));
      }
      return undefined;
    });
  }
  function integer(half: boolean) {
    return signed((a, b) => {
      const shift = half ? 0.5 : 0;
      const l = Math.max(half ? 0 : 1, Math.ceil(a - shift)),
        h = Math.min(half ? 2 ** m - 1 : 2 ** (m + 1), Math.floor(b - shift));
      if (l <= h) {
        const width = (x: number) => (x === 0 ? 0 : x.toString(2).length);
        const k = width(l) + r.index(width(h) - width(l) + 1),
          base = 1n << BigInt(k);
        return Number(between(max(BigInt(l), base >> 1n), min(BigInt(h), base - 1n))) + shift;
      }
      return undefined;
    });
  }
  function edge(nearOne: boolean) {
    return signed((a, b) => {
      const l = bits(a, narrow),
        h = bits(Math.min(b, largest), narrow);
      if (nearOne) {
        const one = bits(1, narrow),
          span = 1n << BigInt(m - 1 - r.index(m));
        const sides = [
          [one, one + span - 1n],
          [one - 2n * span + 1n, one - 1n],
        ];
        if (flip()) sides.reverse();
        for (const [x, y] of sides)
          if (max(l, x) <= min(h, y)) return real(between(max(l, x), min(h, y)), narrow);
      } else {
        const shift = BigInt(m),
          first = max(1n, (l + (1n << shift) - 1n) >> shift),
          last = h >> shift;
        if (first <= last) {
          const v = between(first, last) << shift;
          return real(v - (flip() && v > l ? 1n : 0n), narrow);
        }
      }
      return undefined;
    });
  }
  function fraction() {
    const decimal = flip(),
      q = decimal ? 10 ** (1 + r.index(8)) : 2 * int(1, 500) + 1;
    let n = int(1, decimal ? 100 * q : 300);
    if (n % (decimal ? 5 : q) === 0) n++;
    const x = (flip() ? -n : n) / q;
    if (valid(x)) return x;
    if (valid(-x)) return -x;
    if (finite(high - low)) {
      const d = 2 * int(1, 500) + 1;
      return low + (high - low) * (int(1, d - 1) / d);
    }
    return undefined;
  }
  const neighbor = (x: number) => !narrow && Object.is(x, -0) ? 0 : successor(x);
  function category(i: number) {
    switch (i) {
      case 0:
        return pick(low, high, neighbor(low), low + 1, high - 1, -neighbor(-high));
      case 1:
        return band(normal, real(bits(0.1) - 1n));
      case 2:
        return band(tiny, normal - tiny);
      case 3:
        return edge(true);
      case 4:
      case 5:
        return integer(i === 5);
      case 6:
        return band(2 ** e, largest);
      case 7:
      case 8: {
        const k = i === 7 ? (1 + e) / 2 : (1 - e) / 2;
        return band(2 ** (k - (i === 7 ? 1 : 2)), real(bits(2 ** (k + 1)) - 1n));
      }
      case 10:
        return pick(Infinity, -Infinity);
      case 11:
        return pick(largest, -largest);
      case 12:
        return pick(2 ** (m + 1), -(2 ** (m + 1)));
      case 13:
        return pick(0, -0);
      case 14:
        return edge(false);
      case 15:
        return fraction();
    }
    return undefined;
  }
  const u = r.unit();
  let acc = 0;
  for (const [i, weight] of r.floatWeights.entries()) {
    acc += weight;
    if (u >= acc) continue;
    if (i === 9 && allowNan) {
      const sign = flip() ? 1n << 63n : 0n;
      return sign | 0x7ff0000000000000n | (flip() ? 1n << 51n : between(1n, MASK));
    }
    const x = category(i);
    if (x !== undefined && valid(x)) return bits(x);
    break;
  }
  if (flip()) {
    const x = band(snm, Number.MAX_VALUE);
    if (x !== undefined) return bits(x);
  }
  const t = r.unit(),
    x = Math.max(low, -Number.MAX_VALUE) * (1 - t) + Math.min(high, Number.MAX_VALUE) * t;
  return bits(valid(x) ? x : simplest);
}
