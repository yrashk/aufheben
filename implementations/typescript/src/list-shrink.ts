type Choice = bigint | boolean;
import type { Stream } from "./stream.js";
import { minimize, search } from "./shrink.js";

type Mode = "reduce" | "inspect" | "probe" | "continuation";
function tape(xs: bigint[]): Choice[] {
  const out: Choice[] = [];
  for (const x of xs) out.push(true, x);
  out.push(false);
  return out;
}
function smaller(xs: bigint[], ys: bigint[]) {
  if (xs.length !== ys.length) return xs.length < ys.length;
  const i = xs.findIndex((v, i) => v !== ys[i]);
  return i >= 0 && xs[i] < ys[i];
}

// Lists of nonnegative integers, with a continuation bit before each value.
// Every proposed tape is evaluated by the property, including partial cuts.
export function shrinkList(
  initial: bigint[],
  hi: bigint,
  maximum: number,
  rng: Stream,
  evaluate: (
    choices: Choice[],
    eligible: boolean,
    partial?: boolean,
  ) => boolean,
) {
  let best = initial,
    checkpoint = best;
  const changed = new Set<number>();
  const seen = new Map([[best.join(), { values: best, failed: true }]]);
  function attempt(xs: bigint[], mode: Mode = "reduce") {
    const better = smaller(xs, best);
    if (!better && mode === "reduce") return false;
    const eligible = better && mode !== "inspect";
    const key = xs.join();
    let outcome = seen.get(key);
    if (!outcome || mode === "continuation") {
      if (mode === "probe") rng.spawn();
      outcome = { values: xs, failed: evaluate(tape(xs), eligible) };
      seen.set(key, outcome);
    }
    if (!eligible || !outcome.failed) return false;
    best = xs;
    if (best.length === checkpoint.length)
      best.forEach((x, i) => {
        if (x !== checkpoint[i]) changed.add(i);
      });
    else changed.clear();
    return true;
  }
  function replace(i: number, x: bigint, mode: Mode = "reduce") {
    return (
      x === best[i] || (x >= 0n && x <= hi && attempt(best.with(i, x), mode))
    );
  }
  function lowerOffset() {
    const active = [...changed].filter((i) => best[i] > 0n);
    if (active.length < 2) return;
    const base = best;
    const min = active.map((i) => base[i]).reduce((a, b) => (a < b ? a : b));
    search(
      (k) =>
        k <= min &&
        attempt(base.map((x, i) => (active.includes(i) ? x - k : x))),
    );
    changed.clear();
    checkpoint = best;
  }
  function binary() {
    let old;
    do {
      old = best;
      for (let i = 0; i < best.length; i++) {
        minimize(
          () => best[i],
          (v) => {
            if (!replace(i, v)) return false;
            lowerOffset();
            return true;
          },
          (v) => replace(i, v),
        );
      }
    } while (old !== best);
  }
  function reduceGroup(places: number[]) {
    const group = (v: bigint) =>
      v >= 0n && attempt(best.map((x, i) => (places.includes(i) ? v : x)));
    group(0n);
    for (;;) {
      const v = best[places[0]];
      group(v / 2n);
      for (const step of [2n, 1n])
        search((k) => group(best[places[0]] - k * step));
      if (best[places[0]] === v) return;
    }
  }
  function deleteAndGroup() {
    let old;
    do {
      old = best;
      for (let k = 0; k < 2 * best.length; k++)
        attempt(best.toSpliced(k >> 1, 1));
    } while (old !== best);
    if (best.length < 2) return;
    attempt([]);
    do {
      old = best;
      for (const value of new Set(old)) {
        const places = old.flatMap((x, i) => (x === value ? [i] : []));
        if (value === 0n || places.length < 2) continue;
        reduceGroup(places);
        if (places.length >= 3 && places.length <= 8)
          for (const skip of places) {
            if (places.some((i) => best[i] !== value)) break;
            reduceGroup(places.filter((i) => i !== skip));
          }
      }
    } while (old !== best);
  }
  function raw(ts: Choice[]) {
    const xs: bigint[] = [];
    for (const [i, v] of ts.entries()) {
      if (i % 2) xs.push(BigInt(v));
      else if (!v) {
        attempt(xs);
        return;
      }
    }
    const partial = tape(xs).slice(0, -1);
    if (ts.length % 2) partial.push(true);
    for (const { values } of seen.values()) {
      const choices = tape(values);
      if (partial.every((v, i) => v === choices[i])) return;
    }
    evaluate(partial, false, true);
  }
  function chunks() {
    let ts = tape(best);
    const n = ts.length;
    for (const k of [4, 3, 2, 1])
      for (let i = 0; i + k <= n; i++) raw(ts.toSpliced(i, k));
    for (let k = n - 1; k > 0; k--)
      for (let i = n - k - 1; i >= 0; i--) {
        const shorter = ts.toSpliced(i, k);
        raw(shorter);
        const prev = ts[i - 1];
        if (i && prev) {
          shorter[i - 1] = prev === true ? false : prev - 1n;
          raw(shorter);
        }
      }
    ts = tape(best);
    for (let k = ts.length; k > 0; k >>= 1)
      for (let i = 0; i + k <= ts.length;) {
        if (!ts[i]) {
          i++;
          continue;
        }
        raw(
          ts.map((x, j) =>
            j < i || j >= i + k ? x : typeof x === "boolean" ? false : 0n,
          ),
        );
        i += k;
      }
  }
  function pairPasses() {
    for (;;) {
      const start = best;
      const total = best[0] + best[1];
      let left = 0n,
        right = best[0];
      while (right - left > 1n) {
        const mid = (left + right) / 2n;
        if (total - mid <= hi && attempt([mid, total - mid])) right = mid;
        else left = mid;
      }
      if (best === start) break;
    }
    const [x, y] = best;
    search((k) => k <= x && k <= y && attempt([x - k, y - k]));
    const [a, b] = best;
    for (const v of [0n, a - 1n]) {
      attempt([v, b]);
      attempt([v]);
    }
    attempt([a]);
    attempt([a, 0n]);
    attempt([a, b - 1n]);
    for (const v of [0n, a - 1n]) {
      if ([1n, 2n, 4n].some((k) => b + k <= hi && attempt([v, b + k])))
        continue;
      for (let n = 1n; n <= 128n && n <= hi; n *= 2n) {
        attempt([v, n - 1n]);
        attempt([v, n]);
      }
      attempt([v, hi]);
    }
  }

  function redistribute() {
    if (maximum === 2 && best.length === 2 && best[0] + best[1] > hi)
      return pairPasses();
    if (best.length > 1) {
      let old;
      do {
        old = best;
        for (let i = best.length - 2; i >= 0; i--) {
          const total = best[i] + best[i + 1];
          if (total <= hi) attempt(best.toSpliced(i, 2, 0n, total));
        }
      } while (old !== best);
    }
    if (best.length > 1 && best.length < maximum) attempt(best.slice(0, -1));
    for (let k = 1; k < best.length; k++) attempt(best.slice(0, k));
    for (const target of new Set([0n, best.at(-1)! - 1n])) {
      if (target < 0n) continue;
      const lowered = best.with(-1, target);
      attempt(lowered);
      if (best.length < maximum)
        for (let i = 0; i < 3; i++) raw(tape(lowered).with(-1, true));
    }
  }
  for (let i = 0; i < best.length; i++)
    if (best[i] <= 10n) replace(i, 0n, "inspect");
  let early = false;
  for (;;) {
    const original = best;
    if (early) binary();
    deleteAndGroup();
    for (let i = 0; i < best.length; i++) replace(i, 0n);
    if (best.length > 1) {
      attempt(best.toSorted((a, b) => Number(a - b)));
      chunks();
    }
    const before = best;
    if (!early) binary();
    early =
      original.length === best.length && best.length > 1 && before !== best;
    let old;
    do {
      old = best;
      for (let i = 0; i < best.length; i++) {
        let a = 0n,
          b = best[i];
        while (b - a > 1n) {
          const mid = (a + b) / 2n;
          if (replace(i, mid)) b = mid;
          else a = mid;
        }
      }
    } while (old !== best);
    lowerOffset();
    if (best.length) redistribute();
    for (let i = 0; i < best.length; i++) {
      replace(i, best[i] + 1n, "probe");
      replace(i, hi, "probe");
    }
    if (best.length && best.length < maximum) {
      const r = rng.spawn(),
        extended = best.slice();
      const q = 1 - 1 / (2 + Math.min(5, maximum / 2));
      do {
        extended.push(r.integer(0n, hi));
      } while (extended.length < maximum && r.coin(q));
      attempt(extended, "continuation");
    }
    for (let i = 0; i < best.length; i++)
      for (let d = 1n; d <= 5n; d++) {
        replace(i, best[i] + d, "inspect");
        replace(i, best[i] - d, "inspect");
      }
    if (original === best) return tape(best);
  }
}
