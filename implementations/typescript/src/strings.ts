// Hegel GLOBAL_CONSTANTS_STRINGS, see LICENSE.hegel
const constants = [
  "undefined",
  "null",
  "NULL",
  "nil",
  "NIL",
  "true",
  "false",
  "True",
  "False",
  "TRUE",
  "FALSE",
  "None",
  "none",
  "if",
  "then",
  "else",
  "__dict__",
  "__proto__",
  "0",
  "1e100",
  "0..0",
  "0/0",
  "1/0",
  "+0.0",
  "Infinity",
  "-Infinity",
  "Inf",
  "INF",
  "NaN",
  "999999999999999999999999999999",
  ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~",
  "\u03a9\u2248\u00e7\u221a\u222b\u02dc\u00b5\u2264\u2265\u00f7\u00e5\u00df\u2202\u0192\u00a9\u02d9\u2206\u02da\u00ac\u2026\u00e6\u0153\u2211\u00b4\u00ae\u2020\u00a5\u00a8\u02c6\u00f8\u03c0\u201c\u2018\u00a1\u2122\u00a3\u00a2\u221e\u00a7\u00b6\u2022\u00aa\u00ba\u2013\u2260\u00b8\u02db\u00c7\u25ca\u0131\u02dc\u00c2\u00af\u02d8\u00bf\u00c5\u00cd\u00ce\u00cf\u02dd\u00d3\u00d4\u00d2\u00da\u00c6\u2603\u0152\u201e\u00b4\u2030\u02c7\u00c1\u00a8\u02c6\u00d8\u220f\u201d\u2019`\u2044\u20ac\u2039\u203a\ufb01\ufb02\u2021\u00b0\u00b7\u201a\u2014\u00b1",
  "\u023a",
  "\u023e",
  "\u00e6\u0153\u00c6\u0152\ufb00\u02a4\u02a8\u00df",
  "(\u256f\u00b0\u25a1\u00b0\uff09\u256f\ufe35 \u253b\u2501\u253b)",
  "\ud83d\ude0d",
  "\ud83c\uddfa\ud83c\uddf8",
  "\ud83c\udffb",
  "\ud83d\udc4d\ud83c\udffb",
  "\u0627\u0644\u0643\u0644 \u0641\u064a \u0627\u0644\u0645\u062c\u0645\u0648 \u0639\u0629",
  "\u169b\u1684\u1693\u1690\u168b\u1692\u1684 \u1691\u1684\u1682\u1691\u168f\u1685\u169c",
  "\u0e01\u0e32",
  "\u0e01 \u0e33\u0e01\u0e33",
  "\ud835\udc13\ud835\udc21\ud835\udc1e \ud835\udc2a\ud835\udc2e\ud835\udc22\ud835\udc1c\ud835\udc24 \ud835\udc1b\ud835\udc2b\ud835\udc28\ud835\udc30\ud835\udc27 \ud835\udc1f\ud835\udc28\ud835\udc31 \ud835\udc23\ud835\udc2e\ud835\udc26\ud835\udc29\ud835\udc2c \ud835\udc28\ud835\udc2f\ud835\udc1e\ud835\udc2b \ud835\udc2d\ud835\udc21\ud835\udc1e \ud835\udc25\ud835\udc1a\ud835\udc33\ud835\udc32 \ud835\udc1d\ud835\udc28\ud835\udc20",
  "\ud835\udd7f\ud835\udd8d\ud835\udd8a \ud835\udd96\ud835\udd9a\ud835\udd8e\ud835\udd88\ud835\udd90 \ud835\udd87\ud835\udd97\ud835\udd94\ud835\udd9c\ud835\udd93 \ud835\udd8b\ud835\udd94\ud835\udd9d \ud835\udd8f\ud835\udd9a\ud835\udd92\ud835\udd95\ud835\udd98 \ud835\udd94\ud835\udd9b\ud835\udd8a\ud835\udd97 \ud835\udd99\ud835\udd8d\ud835\udd8a \ud835\udd91\ud835\udd86\ud835\udd9f\ud835\udd9e \ud835\udd89\ud835\udd94\ud835\udd8c",
  "\ud835\udc7b\ud835\udc89\ud835\udc86 \ud835\udc92\ud835\udc96\ud835\udc8a\ud835\udc84\ud835\udc8c \ud835\udc83\ud835\udc93\ud835\udc90\ud835\udc98\ud835\udc8f \ud835\udc87\ud835\udc90\ud835\udc99 \ud835\udc8b\ud835\udc96\ud835\udc8e\ud835\udc91\ud835\udc94 \ud835\udc90\ud835\udc97\ud835\udc86\ud835\udc93 \ud835\udc95\ud835\udc89\ud835\udc86 \ud835\udc8d\ud835\udc82\ud835\udc9b\ud835\udc9a \ud835\udc85\ud835\udc90\ud835\udc88",
  "\ud835\udce3\ud835\udcf1\ud835\udcee \ud835\udcfa\ud835\udcfe\ud835\udcf2\ud835\udcec\ud835\udcf4 \ud835\udceb\ud835\udcfb\ud835\udcf8\ud835\udd00\ud835\udcf7 \ud835\udcef\ud835\udcf8\ud835\udd01 \ud835\udcf3\ud835\udcfe\ud835\udcf6\ud835\udcf9\ud835\udcfc \ud835\udcf8\ud835\udcff\ud835\udcee\ud835\udcfb \ud835\udcfd\ud835\udcf1\ud835\udcee \ud835\udcf5\ud835\udcea\ud835\udd03\ud835\udd02 \ud835\udced\ud835\udcf8\ud835\udcf0",
  "\ud835\udd4b\ud835\udd59\ud835\udd56 \ud835\udd62\ud835\udd66\ud835\udd5a\ud835\udd54\ud835\udd5c \ud835\udd53\ud835\udd63\ud835\udd60\ud835\udd68\ud835\udd5f \ud835\udd57\ud835\udd60\ud835\udd69 \ud835\udd5b\ud835\udd66\ud835\udd5e\ud835\udd61\ud835\udd64 \ud835\udd60\ud835\udd67\ud835\udd56\ud835\udd63 \ud835\udd65\ud835\udd59\ud835\udd56 \ud835\udd5d\ud835\udd52\ud835\udd6b\ud835\udd6a \ud835\udd55\ud835\udd60\ud835\udd58",
  "\u0287\u01dd\u026f\u0250 \u0287\u1d09s \u0279olop \u026fnsd\u1d09 \u026f\u01dd\u0279o\u02e5",
  "NUL",
  "COM1",
  "LPT1",
  "Scunthorpe",
  "\u1e70\u033a\u033a\u0315o\u035e \u0337i\u0332\u032c\u0347\u032a\u0359n\u031d\u0317\u0355v\u031f\u031c\u0318\u0326\u035fo\u0336\u0319\u0330\u0320k\u00e8\u035a\u032e\u033a\u032a\u0339\u0331\u0324 \u0316t\u031d\u0355\u0333\u0323\u033b\u032a\u035eh\u033c\u0353\u0332\u0326\u0333\u0318\u0332e\u0347\u0323\u0330\u0326\u032c\u034e \u0322\u033c\u033b\u0331\u0318h\u035a\u034e\u0359\u031c\u0323\u0332\u0345i\u0326\u0332\u0323\u0330\u0324v\u033b\u034de\u033a\u032d\u0333\u032a\u0330-m\u0322i\u0345n\u0316\u033a\u031e\u0332\u032f\u0330d\u0335\u033c\u031f\u0359\u0329\u033c\u0318\u0333 \u031e\u0325\u0331\u0333\u032dr\u031b\u0317\u0318e\u0359p\u0360r\u033c\u031e\u033b\u032d\u0317e\u033a\u0320\u0323\u035fs\u0318\u0347\u0333\u034d\u031d\u0349e\u0349\u0325\u032f\u031e\u0332\u035a\u032c\u035c\u01f9\u032c\u034e\u034e\u031f\u0316\u0347\u0324t\u034d\u032c\u0324\u0353\u033c\u032d\u0358\u0345i\u032a\u0331n\u0360g\u0334\u0349 \u034f\u0349\u0345c\u032c\u031fh\u0361a\u032b\u033b\u032f\u0358o\u032b\u031f\u0316\u034d\u0319\u031d\u0349s\u0317\u0326\u0332.\u0328\u0339\u0348\u0323",
  "\u092e\u0928\u0940\u0937 \u0645\u0646\u0634",
  "\u092a\u0928\u094d\u0939 \u092a\u0928\u094d\u0939 \u0924\u094d\u0930 \u0930\u094d\u091a \u0915\u0943\u0915\u0943 \u0921\u094d\u0921 \u0928\u094d\u0939\u0943\u0947 \u0625\u0644\u0627 \u0628\u0633\u0645 \u0627\u0644\u0644\u0647",
  "lorem \u0644\u0627 \u0628\u0633\u0645 \u0627\u0644\u0644\u0647 ipsum \u4f60\u597d1234\u4f60\u597d",
  "a\nb\rc\u0085d\u000be\ff\u2028g\u2029h\r\ni",
];
import type { Stream } from "./stream.js";
export interface CharacterFilterOptions {
  alphabet?: string;
  codec?: string;
  minCodepoint?: number;
  maxCodepoint?: number;
  categories?: readonly string[];
  excludeCategories?: readonly string[];
  includeCharacters?: string;
  excludeCharacters?: string;
}
export interface BinaryOptions {
  minSize?: number;
  maxSize?: number;
}
export interface TextOptions extends CharacterFilterOptions, BinaryOptions {}
export function bounds({ minSize: a = 0, maxSize }: BinaryOptions) {
  const b = maxSize === undefined || maxSize >= 2 ** 64 ? (a > 100 ? a + 100 : 100) : maxSize;
  if (!Number.isSafeInteger(a) || !Number.isSafeInteger(b) || a < 0 || a > b)
    throw RangeError("Invalid size bounds");
  return { min_size: a, max_size: b };
}
function length(r: Stream, a: number, b: number) {
  if (a === b) return a;
  const p = 1 - 1 / (2 + Math.min(Math.max(a, 5), (b - a) / 2));
  return Math.min(b, a + Math.floor(Math.log(r.unit()) / Math.log(p)));
}
export function bytes(opts: BinaryOptions) {
  const constraints = bounds(opts),
    { min_size: a, max_size: b } = constraints;
  const pool = [new Uint8Array(a)];
  if (a === 0 && b > 0) pool.push(Uint8Array.of(0));
  if (a <= 1 && b >= 1) pool.push(Uint8Array.of(255));
  return {
    constraints,
    valid: (x: unknown): x is Uint8Array =>
      x instanceof Uint8Array && x.length >= a && x.length <= b,
    sample(r: Stream | null) {
      if (!r) return pool[0].slice();
      if (r.unit() < pool.length * 0.01) return pool[r.index(pool.length)].slice();
      return Uint8Array.from({ length: length(r, a, b) }, () => Number((r.word() >> 32n) & 255n));
    },
  };
}
// Store scalar intervals and their cumulative offsets. Sampling needs random
// access in shrink order without materializing the entire Unicode alphabet.
function buildAlphabet({
  alphabet,
  codec,
  minCodepoint,
  maxCodepoint,
  categories,
  excludeCategories,
  includeCharacters,
  excludeCharacters,
}: CharacterFilterOptions) {
  const intervals: number[][] = [],
    ends: number[] = [];
  let n = 0;
  function add(x: number, y = x) {
    if (x > y) return;
    const prev = intervals.at(-1);
    if (prev && prev[1] + 1 === x) {
      prev[1] = y;
      ends.pop();
    } else intervals.push([x, y]);
    n += y - x + 1;
    ends.push(n);
  }
  if (alphabet !== undefined) {
    if (
      [
        codec,
        minCodepoint,
        maxCodepoint,
        categories,
        excludeCategories,
        includeCharacters,
        excludeCharacters,
      ].some((x) => x !== undefined)
    )
      throw Error("Cannot combine alphabet with other character filtering options");
    for (const cp of [...new Set(Array.from(alphabet, (c) => c.codePointAt(0)!))].sort(
      (a, b) => a - b,
    ))
      add(cp);
  } else {
    const limits: Record<string, number> = {
      ascii: 127,
      "latin-1": 255,
      "utf-8": 0x10ffff,
    };
    const limit = limits[codec ?? "utf-8"];
    if (typeof limit !== "number") throw RangeError("Unsupported codec");
    const lo = minCodepoint ?? 0,
      hi = Math.min(maxCodepoint ?? limit, limit);
    const included = new Set(includeCharacters),
      excluded = new Set(excludeCharacters);
    const patterns = (cats: readonly string[]) =>
      cats.map((c) => new RegExp("\\p{General_Category=" + c + "}", "u"));
    if (!categories && !excludeCategories && !included.size && !excluded.size) {
      add(lo, Math.min(hi, 0xd7ff));
      add(Math.max(0xe000, lo), hi);
    } else {
      const yes = patterns(categories ?? []),
        no = patterns(excludeCategories ?? []);
      for (let cp = 0; cp <= limit; cp++) {
        if (cp >= 0xd800 && cp < 0xe000) continue;
        const c = String.fromCodePoint(cp);
        if (
          !excluded.has(c) &&
          (included.has(c) ||
            (cp >= lo &&
              cp <= hi &&
              (!categories || yes.some((re) => re.test(c))) &&
              !no.some((re) => re.test(c))))
        )
          add(cp);
      }
    }
  }
  function below(cp: number) {
    let count = 0;
    for (const [x, y] of intervals) {
      if (cp <= x) break;
      count += Math.min(cp, y + 1) - x;
    }
    return count;
  }
  const start = below(48),
    end = Math.min(n, below(90) + 1);
  function at(i: number) {
    const j = i < end - start ? i + start : i < end ? end - i - 1 : i;
    let l = 0,
      h = ends.length;
    while (l < h) {
      const mid = (l + h) >> 1;
      if (ends[mid] <= j) l = mid + 1;
      else h = mid;
    }
    return String.fromCodePoint(intervals[l][1] + 1 + j - ends[l]);
  }
  return {
    intervals,
    n,
    at,
    has: (c: string) => {
      const cp = c.codePointAt(0)!;
      return below(cp + 1) > below(cp);
    },
  };
}
// Compiling category filters may visit all 1,112,064 scalar values.
// Keep a bounded cache across callbacks that rebuild the same generator.
const compiled = new Map<string, ReturnType<typeof buildAlphabet>>();
function alphabet({ minSize: _min, maxSize: _max, ...options }: TextOptions) {
  if (options.alphabet !== undefined) return buildAlphabet(options);
  const key = JSON.stringify(options);
  const existing = compiled.get(key);
  if (existing) return existing;
  const result = buildAlphabet(options);
  for (const interval of result.intervals) Object.freeze(interval);
  Object.freeze(result.intervals);
  if (compiled.size >= 16) compiled.delete(compiled.keys().next().value!);
  compiled.set(key, result);
  return result;
}
export function strings(opts: TextOptions) {
  const { intervals, n, at, has } = alphabet(opts);
  const constraints = { ...bounds(opts), intervals },
    { min_size: a, max_size: b } = constraints;
  if (!n && a) throw RangeError("empty alphabet requires a zero minimum");
  const zero = n ? at(0) : "";
  const pool = [zero.repeat(a)];
  if (!a && b) pool.push("");
  for (const k of [1, 2]) if (a <= k && k <= b) pool.push(zero.repeat(k));
  function valid(x: unknown): x is string {
    if (typeof x !== "string") return false;
    const chars = [...x];
    return chars.length >= a && chars.length <= b && chars.every(has);
  }
  pool.push(...constants.filter(valid));
  return {
    constraints,
    valid,
    sample(r: Stream | null) {
      if (!r || !n) return pool[0];
      if (r.unit() < Math.min(0.5, pool.length * 0.01)) return pool[r.index(pool.length)];
      const subset = Array.from({ length: 1 + r.index(Math.min(n, 10)) }, () =>
        at(n <= 256 ? r.index(n) : r.unit() < 0.2 ? 256 + r.index(n - 256) : r.index(256)),
      );
      return Array.from({ length: length(r, a, b) }, () => subset[r.index(subset.length)]).join("");
    },
  };
}
