type Choice = bigint | boolean;
import type { Stream } from "./stream.js";
import { minimize, search } from "./shrink.js";

type Mode = "reduce" | "inspect" | "probe" | "continuation";
function variableTape(xs: bigint[]): Choice[] {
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

// Variable-length lists use continuation bits. Fixed pairs only store the integers.
// Every proposed tape is evaluated by the property, including partial cuts.
export function shrinkList(
  initial: bigint[],
  hi: bigint,
  minimum: number,
  maximum: number,
  rng: Stream,
  evaluate: (
    choices: Choice[],
    eligible: boolean,
    partial?: boolean,
  ) => boolean,
) {
  const pair = minimum === maximum;
  const tape = (xs: bigint[]): Choice[] => pair ? xs : variableTape(xs);
  let improvements = 0;
  let best = initial,
    checkpoint = best;
  const changed = new Set<number>();
  const seen = new Map([[best.join(), { values: best, failed: true }]]);
  function attempt(xs: bigint[], mode: Mode = "reduce") {
    if (improvements >= 500 || xs.length < minimum) return false;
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
    improvements++;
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
    const v = best[places[0]];
    search((k) => group(v >> k));
    for (const step of [2n, 1n])
      search((k) => group(best[places[0]] - k * step));
  }
  function deleteSpans() {
    let old;
    do {
      old = best;
      let previous = -1;
      for (let k = 0; k < 2 * best.length; k++) {
        const i = k >> 1,
          xs = best.toSpliced(i, 1);
        if (xs.length >= minimum) attempt(xs);
        else if (previous !== i) {
          previous = i;
          raw(tape(xs));
        }
      }
    } while (old !== best);
  }
  function duplicates() {
    let old;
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
  const partials = new Map<string, Choice[]>();
  function raw(ts: Choice[]) {
    const xs: bigint[] = [];
    for (const [i, v] of ts.entries()) {
      if (i % 2) xs.push(BigInt(v));
      else if (!v && xs.length >= minimum) {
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
    // An exhausted path predicts only its strict prefixes.
    for (const path of partials.values())
      if (
        path.length > partial.length &&
        partial.every((v, i) => path[i] === v)
      )
        return;
    partials.set(partial.join(), partial);
    evaluate(partial, false, true);
  }
  // Boolean and bigint slots have disjoint string representations.
  // Check forced markers only after locating the previous typed window.
  function repeatCuts(ts: Choice[]) {
    const forced = (i: number) =>
      i % 2 === 0 && (i / 2 < minimum || i / 2 === maximum);
    const cuts = new Map<string, [number, number]>();
    for (let width = 4; width > 0; width--) {
      const last = new Map<string, number>();
      for (let i = 0; i + width <= ts.length; i++) {
        const window = ts.slice(i, i + width);
        const key = window.join();
        const j = last.get(key);
        last.set(key, i);
        if (j === undefined || i - j < 2) continue;
        if (window.every((_, k) => forced(i + k) === forced(j + k)))
          cuts.set([j, i].join(), [j, i]);
      }
    }
    const ordered = [...cuts.values()].sort(([a, b], [c, d]) => c - a || d - b);
    for (const [start, end] of ordered) {
      const current = tape(best);
      if (end <= current.length) raw(current.toSpliced(start, end - start));
    }
  }
  function chunks() {
    let ts = tape(best);
    const n = ts.length;
    for (const k of [5, 4, 3, 2, 1])
      for (let i = 0; i + k <= n; i++) raw(ts.toSpliced(i, k));
    for (let k = Math.min(8, n - 1); k > 0; k--)
      for (let i = n - k - 1; i >= 0; i--) {
        const shorter = ts.toSpliced(i, k);
        raw(shorter);
        const prev = ts[i - 1];
        if (i && prev) {
          shorter[i - 1] = prev === true ? false : prev - 1n;
          raw(shorter);
        }
      }
    repeatCuts(ts);
    ts = tape(best);
    for (let k = ts.length; k > 0; k >>= 1)
      for (let i = 0; i + k <= ts.length;) {
        if (!ts[i]) {
          i++;
          continue;
        }
        let forced = i + k === ts.length && best.length === maximum;
        for (let j = 0; j < minimum; j++)
          forced ||= i <= 2 * j && 2 * j < i + k;
        if (!forced)
          raw(
            ts.map((x, j) =>
              j < i || j >= i + k ? x : typeof x === "boolean" ? false : 0n,
            ),
          );
        i += k;
      }
  }
  function coordinated() {
    const n = best.length;
    function two(i: number, x: bigint, j: number, y: bigint) {
      return attempt(best.with(i, x).with(j, y));
    }
    // Transfer to nearby integers, then lower both together.
    for (;;) {
      const start = best;
      for (let gap = 1; gap < Math.min(n, 8); gap++) {
        for (let i = n - gap - 1; i >= 0; i--) {
          const j = i + gap,
            total = best[i] + best[j];
          if (total <= hi && two(i, 0n, j, total)) continue;
          let left = 0n,
            right = best[i];
          while (right - left > 1n) {
            const mid = (left + right) / 2n;
            if (total - mid <= hi && two(i, mid, j, total - mid)) right = mid;
            else left = mid;
          }
        }
      }
      if (best === start) break;
    }
    for (let i = 0; i < n; i++)
      for (let j = i + 1; j < Math.min(n, i + 4); j++) {
        const x = best[i],
          y = best[j];
        search((k) => k <= x && k <= y && two(i, x - k, j, y - k));
      }
    if (n < maximum && attempt(best.slice(0, -1))) return;
    // In this pass gaps count continuation bits as well as integers.
    for (const gap of pair ? [2] : [1, 2, 3])
      for (let i = 0; i < n; i++) {
        if (gap === 1 && attempt(best.slice(0, i))) return;
        const a = best[i];
        if (!a) continue;
        for (const v of new Set([0n, a - 1n])) {
          const xs = best.with(i, v);
          if (gap === 2) {
            if (i + 1 >= n) continue;
            const b = best[i + 1];
            if (pair) two(i, v, i + 1, b);
            if (
              [1n, 2n, 4n].some((k) => b + k <= hi && two(i, v, i + 1, b + k))
            )
              continue;
            for (let k = 1n; k <= 128n && k <= hi; k *= 2n) {
              two(i, v, i + 1, k - 1n);
              two(i, v, i + 1, k);
            }
            two(i, v, i + 1, hi);
          } else {
            if (gap === 1) attempt(xs);
            const size = i + (gap === 1 ? 1 : 2);
            if (size < n && attempt(xs.slice(0, size))) return;
            if (size === n && n < maximum)
              for (let k = 0; k < 3; k++) raw(tape(xs).with(-1, true));
          }
        }
      }
  }
  function redistribute() {
    if (best.length >= 2 && best.reduce((a, b) => a + b) > hi)
      return coordinated();
    if (best.length > 1) {
      let old;
      do {
        old = best;
        for (let gap = 1; gap < Math.min(8, best.length); gap++)
          for (let i = best.length - gap - 1; i >= 0; i--) {
            const j = i + gap;
            attempt(best.with(i, 0n).with(j, best[i] + best[j]));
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
  if (pair) attempt([0n, 0n]);
  let early = false,
    afterDelete = false,
    groupsFirst = false;
  for (;;) {
    const original = best;
    if (early) binary();
    if (pair) duplicates();
    else if (groupsFirst) {
      duplicates();
      const size = best.length;
      deleteSpans();
      if (best.length < size) groupsFirst = false;
    } else {
      const size = best.length;
      deleteSpans();
      const beforeGroups = best;
      duplicates();
      groupsFirst = size === best.length && best !== beforeGroups;
    }
    if (afterDelete) binary();
    if (minimum) attempt(Array<bigint>(minimum).fill(0n));
    let previous: bigint[];
    do {
      previous = best;
      for (let i = 0; i < best.length; i++) replace(i, 0n);
    } while (!pair && previous !== best);
    if (pair) {
      if (attempt(best.toSorted((a, b) => Number(a - b)))) {
        replace(0, 0n);
        replace(1, 0n);
      }
      const tail = best[1];
      if (improvements < 500 && ![...seen.values()].some(entry => entry.values[0] === tail)) {
        for (let i = 0; i < 2; i++) evaluate([tail], false, true);
      }
    } else if (best.length > 1) {
      attempt(best.toSorted((a, b) => Number(a - b)));
      chunks();
    }
    const before = best;
    if (!early && !afterDelete) binary();
    afterDelete =
      original.length > best.length &&
      best.length === minimum &&
      minimum > 1 &&
      before !== best;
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
    if (pair) coordinated();
    else if (best.length) redistribute();
    for (let i = 0; i < best.length; i++) {
      replace(i, best[i] + 1n, "probe");
      replace(i, hi, "probe");
    }
    if (best.length && best.length < maximum) {
      const r = rng.spawn(),
        extended = best.slice();
      const q = 1 - 1 / (2 + Math.min(5, (maximum - minimum) / 2));
      for (;;) {
        extended.push(r.integer(0n, hi));
        if (extended.length === maximum || !r.coin(q)) {
          attempt(extended, "continuation");
          break;
        }
        if (extended.length === best.length + 8) {
          evaluate(tape(extended).with(-1, true), false, true);
          break;
        }
      }
    }
    for (let i = 0; i < best.length; i++)
      for (let d = 1n; d <= 5n; d++) {
        replace(i, best[i] + d, "inspect");
        replace(i, best[i] - d, "inspect");
      }
    if (original === best) return tape(best);
  }
}
