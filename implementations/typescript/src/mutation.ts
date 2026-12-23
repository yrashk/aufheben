import { type Choice, choicesOf } from "./blob.js";
import type { TestCase } from "./index.js";
import type { Stream } from "./stream.js";
import { isDeepStrictEqual } from "node:util";

export type Span = [number, number];
export function key(tape: Choice[]) {
  return JSON.stringify(tape, (_, v) => (typeof v === "bigint" ? ["i", String(v)] : v));
}

// Generate lazily so a discarded proposal still consumes its case stream
// before we choose the next pair of spans.
export function* mutate(tc: TestCase, rng: Stream, seen: Set<string>) {
  const groups = [...tc.spans.values()]
    .map((spans) =>
      [...new Map(spans.map((s) => [s.join(), s])).values()].sort(
        ([a, b], [c, d]) => a - c || b - d,
      ),
    )
    .filter((g) => g.length > 1);
  if (!groups.length) return;
  const values = choicesOf(tc.nodes);
  for (let k = 0; k < 5; k++) {
    const g = groups[rng.index(groups.length)];
    const i = rng.index(g.length);
    let j = rng.index(g.length - 1);
    if (j >= i) j++;
    const [a, b] = g[Math.min(i, j)],
      [c, d] = g[Math.max(i, j)];
    if (a === b || c === d || !isDeepStrictEqual(tc.nodes[a].constraints, tc.nodes[c].constraints))
      continue;
    let prefix: Choice[];
    if (d <= b) prefix = values.slice(0, c).concat(values.slice(a));
    else {
      const src = rng.word() >> 63n ? values.slice(a, b) : values.slice(c, d);
      prefix = values.slice(0, a).concat(src, values.slice(b, c), src, values.slice(d));
    }
    if (!seen.has(key(prefix))) yield prefix;
  }
}
