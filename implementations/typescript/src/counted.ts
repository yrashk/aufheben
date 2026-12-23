import type { Stream } from "./stream.js";

export interface Counted {
  hi: number;
  sized: boolean;
}

const zeros = (n: number) => [n, ...Array<number>(n).fill(0)];
// A single surviving reading may also determine failure. Use the original
// callback so rejections, interruptions and changed bounds are observable.
export function shrinkCounted(
  initial: number[],
  { hi, sized }: Counted,
  rng: Stream,
  evaluate: (xs: bigint[], eligible: boolean, partial: boolean) => boolean,
) {
  const n = initial[0];
  const limit = (k: number) => (sized ? Math.floor(hi / Math.max(k, 1)) : hi);
  const seen = new Set([initial.join()]);
  function probe(prefix: number[], extra = 0, accept = false) {
    const xs = prefix.slice();
    if (extra) {
      const child = rng.spawn();
      while (extra-- && xs.length <= xs[0])
        xs.push(Number(child.integer(0n, BigInt(limit(xs[0])))));
    }
    const failed = evaluate(xs.map(BigInt), accept, true);
    if (!failed && accept)
      throw Error("count reduction did not reproduce");
    seen.add(xs.join());
    return failed;
  }
  function attempt(xs: number[], accept = false) {
    if (!seen.has(xs.join())) probe(xs, 0, accept);
  }
  // Probe zero once for small counts. Large counts run the duplicate
  // pass first and are supported only when zero also fails.
  if (!n || n > 10 || evaluate([0n], false, true)) {
    if (n > 10) {
      initial.forEach((x, i) => {
        if (x && x <= 10) probe(initial.with(i, 0));
      });
      let best = initial;
      for (const x of new Set(initial)) {
        if (!x || initial.indexOf(x) === initial.lastIndexOf(x)) continue;
        if (x === n) break;
        best = best.map((v) => (v === x ? 0 : v));
        probe(best, 0, true);
      }
      probe([0], 0, true);
    }
    for (let round = 0; round < (n > 10 ? 2 : 1); round++) {
      if (hi) for (const k of new Set([1, hi])) probe([k], 16);
      for (let pass = 0; pass < 6; pass++)
        for (let k = 2; k < Math.min(hi, 6); k++) if (k !== n) probe([k]);
    }
    return [0n];
  }
  if (hi > 10) throw Error("unsupported positive count reduction");
  // Discover the smallest failing count by executing the callback.
  // Retry shorter passing prefixes with three independent suffixes.
  let m = 1;
  for (; m < n; m++) {
    const prefix = [m, ...initial.slice(1, m + 1)];
    seen.add(prefix.join());
    if (evaluate(prefix.map(BigInt), true, false)) break;
    for (let i = 0; i < 3; i++) probe([m], 16);
  }
  let best = [m, ...initial.slice(1, m + 1)];
  // Retain a unit reading if replacing it with zero loses the failure.
  const base = m === 1 && best[1] > 0 && !probe([1, 0]) ? 1 : 0;
  if (base && best[1] > 1) {
    if (best[1] !== n) {
      for (let i = 0; i < 2; i++) probe([best[1]]);
    }
    probe([1, 1], 0, true);
  }
  const minimum = zeros(m).with(1, base);
  const changed = best.some((x, i) => x !== minimum[i]);
  const bound = limit(m);
  for (let i = 1; i <= m; i++) attempt(best.with(i, 0));
  if (m === 2) {
    const [, a, b] = best;
    if (a === 2) attempt([1, 1]);
    if (a && b) probe(zeros(2), 0, true);
    for (const v of [0, 1, 2, 4, 3, 7, 8, bound])
      if (v <= bound) attempt([1, v]);
  }
  if (m >= 3) {
    // Reduce duplicates as a group, including occurrences of the count.
    let previous;
    do {
      previous = best;
      for (const x of new Set(best)) {
        if (!x || best.indexOf(x) === best.lastIndexOf(x)) continue;
        if (x === m)
          for (const k of [m >> 1, m - 2, m - 1])
            attempt(best.slice(0, k + 1).map((v) => (v === m ? k : v)));
        if (best.slice(1).filter((v) => v === x).length >= 2) {
          best = best.map((v, i) => (i && v === x ? 0 : v));
          attempt(best, true);
        }
      }
    } while (previous !== best);
    for (let i = 1; i <= m; i++) {
      best = best.with(i, 0);
      attempt(best, true);
    }
    for (let i = Math.max(1, m - 8); i < m; i++) {
      const prefix = zeros(m - 1).slice(0, i + 1);
      if (![...seen].some((s) => s.startsWith(prefix.join() + ",")))
        attempt(prefix);
    }
    const masked = m - 2 ** Math.floor(Math.log2(m));
    for (const k of [
      1,
      masked,
      ...[2, 3, 5, 7, 10].map((d) => Math.floor(m / d)),
      m - 2,
      m - 1,
    ])
      if (k) attempt(zeros(k));
    // Delete a suffix, then try redistributing the count to an element.
    for (let i = 0; i < Math.min(8, m); i++)
      for (let k = m >> 1; k < m; k = Math.max(k + 1, (m + k) >> 1)) {
        if (!i) attempt(zeros(k));
        else if (i <= k && m - k <= bound) attempt(zeros(k).with(i, m - k));
      }
    for (let i = 1; i < Math.min(m, 4); i++)
      for (const v of [2, 4, 3, 7, 8, bound])
        if (v <= bound) attempt(zeros(m - 1).with(i, v));
  }
  // Continuation probes allocate a child even for an already complete tape.
  function elements(values: number[], extra: number) {
    for (let i = 1; i <= m; i++)
      for (const x of values) {
        const xs = zeros(m).with(i, x);
        if (!seen.has(xs.join())) probe(xs, extra);
      }
  }
  for (let round = 0; round < (changed ? 2 : 1); round++) {
    for (const k of new Set([m + 1, hi]))
      if (k > m && k <= hi) probe(minimum.with(0, k), 16);
    elements([Math.min(base + 1, bound), bound], 16);
    for (let pass = 0; pass < 6; pass++) {
      for (let d = 1; d <= 5; d++) {
        const k = m + d;
        if (k <= hi) {
          if (d !== 1 && k !== hi && (k !== n || changed))
            probe(minimum.with(0, k));
          if (limit(k) !== bound) for (let j = 0; j < 5; j++) probe([k], m);
        }
        if (m >= 3 && m > d) attempt(zeros(m - d));
      }
      elements(
        [1, 2, 3, 4, 5].map((x) => x + base).filter((x) => x <= bound),
        0,
      );
    }
  }
  return minimum.map(BigInt);
}
