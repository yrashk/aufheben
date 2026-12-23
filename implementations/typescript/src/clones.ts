// Nested proposals are always replayed by the user callback. The parent
// schedule works in creation order, regardless of the order of draws.
import type { Choice } from "./blob.js";
import type { Node } from "./index.js";
import { minimize, rank, search, shrink } from "./shrink.js";

type IntNode = Extract<Node, { type: "integer" }>;
type Evaluate = (
  tape: Choice[],
  eligible: boolean,
  partial?: boolean,
) => boolean;
type Pass = () => void;
function nest(values: Choice[], depth: number) {
  for (let i = 0; i < depth; i++) values = [{ clone: values }];
  return values;
}

// A productive pass runs earlier in subsequent sweeps. Repeated
// interruptions are observable and must never be cached.
function schedule(current: () => unknown, passes: Pass[]) {
  for (;;) {
    const improved: Pass[] = [],
      idle: Pass[] = [];
    for (const pass of passes) {
      const start = current();
      pass();
      (start === current() ? idle : improved).push(pass);
    }
    if (!improved.length) return;
    passes = improved.concat(idle);
  }
}
function repeat(current: () => unknown, pass: Pass) {
  for (;;) {
    const start = current();
    pass();
    if (current() === start) return;
  }
}
function emptyLeaf(remove: Pass) {
  // One node deletion and eight descending block widths.
  for (let i = 0; i < 9; i++) remove();
}
const abs = (x: bigint) => (x < 0n ? -x : x);
const min = (x: bigint, y: bigint) => (x < y ? x : y);
const center = ({ min_value: lo, max_value: hi }: IntNode["constraints"]) =>
  lo > 0n ? lo : hi < 0n ? hi : 0n;

function siblings(leaves: IntNode[], evaluate: Evaluate) {
  const best = leaves.map((n) => n.value);
  const tape = (xs: (bigint | null)[]) =>
    xs.map((x) => ({ clone: x === null ? [] : [x] }));
  const seen = new Map([[best.join(), true]]);
  const prefixes = new Set([best[0]]);
  function probe(xs: bigint[], eligible: boolean) {
    const key = xs.join();
    if (!seen.has(key)) {
      prefixes.add(xs[0]);
      seen.set(key, evaluate(tape(xs), eligible));
    }
    return seen.get(key)!;
  }
  // Dropping the first child leaves the second child as a potential
  // donor. Before the first interruption, predict the prefix after
  // resolving that donor against the receiving child's constraints.
  function structural(first: boolean) {
    const [a, b] = best;
    const { min_value: lo, max_value: hi } = leaves[0].constraints;
    let prefix = b;
    if (first && (b < lo || b > hi)) {
      prefix = center(leaves[0].constraints);
      if (b !== center(leaves[1].constraints) && hi > lo)
        prefix += prefix < hi ? 1n : -1n;
    }
    const cut = (xs: (bigint | null)[]) => evaluate(tape(xs), false, true);
    if (!prefixes.has(prefix)) {
      cut([b]);
      cut([b]);
    }
    if (a === b) cut([null, null]);
    cut([null, null]);
    cut([null, b]);
    cut([a, null]);
  }
  function descend() {
    leaves.forEach(({ constraints: { min_value, max_value } }, i) => {
      best[i] = shrink(
        best[i],
        min_value,
        max_value,
        (v, eligible) => probe(best.with(i, v), eligible),
        () =>
          emptyLeaf(() =>
            evaluate(tape(i ? [best[0], null] : [null, best[1]]), false, true),
          ),
      );
    });
  }
  const start = best.join();
  structural(true);
  repeat(() => best.join(), descend);
  if (best.join() !== start) {
    descend();
    structural(false);
  }
  return tape(best);
}

export function shrinkClones(nodes: Node[], evaluate: Evaluate): Choice[] {
  if (nodes.length === 2) {
    const leaves = nodes.flatMap((n) =>
      n.type === "clone" &&
      n.value.length === 1 &&
      n.value[0].type === "integer"
        ? [n.value[0]]
        : [],
    );
    if (leaves.length === 2) return siblings(leaves, evaluate);
  }
  let depth = 0;
  while (nodes.length === 1 && nodes[0].type === "clone") {
    nodes = nodes[0].value;
    depth++;
  }
  if (
    !depth ||
    !nodes.every((n) => n.type === "integer") ||
    nodes.length < 1 ||
    nodes.length > 2
  )
    throw Error("unsupported clone shrink shape");
  const first = nodes[0];
  let best = nodes.map((n) => n.value);
  const current = () => best;
  const cut = (level: number) => evaluate(nest([], level), false, true);
  const remove = (level: number) => {
    if (level) emptyLeaf(() => cut(level));
  };
  const seen = new Map([[first.value, true]]);
  function scalar() {
    const x = shrink(
      best[0],
      first.constraints.min_value,
      first.constraints.max_value,
      (x, eligible) => {
        if (!seen.has(x)) seen.set(x, evaluate(nest([x], depth), eligible));
        return seen.get(x)!;
      },
      () => remove(depth),
    );
    if (x !== best[0]) best = [x];
  }
  const leaf =
    best.length === 1
      ? scalar
      : pair(nodes, depth, evaluate, (xs) => (best = xs));
  function descend(level: number) {
    if (level === depth) return leaf();
    schedule(current, [
      () => remove(level),
      () => cut(level + 1),
      () => repeat(current, () => descend(level + 1)),
    ]);
  }
  descend(0);
  return nest(best, depth);
}

// A nested pair can have distinct upper limits when both bases are zero.
// Work in offsets so a narrow interval anywhere on the number line uses
// the same passes, even when its endpoints cannot fit in a machine word.
function pair(
  nodes: IntNode[],
  depth: number,
  evaluate: Evaluate,
  update: (values: bigint[]) => void,
) {
  const [a, b] = nodes.map((n) => n.constraints);
  if (
    (a.min_value !== 0n || b.min_value !== 0n) &&
    (a.min_value !== b.min_value || a.max_value !== b.max_value)
  )
    throw Error("incompatible pair bounds");
  const origin = center(a),
    reflected = a.max_value < 0n;
  const restore = (x: bigint) => (reflected ? origin - x : origin + x);
  const lo = reflected ? 0n : a.min_value - origin;
  const hi = reflected ? a.max_value - a.min_value : a.max_value - origin;
  const limits = [hi, origin === 0n ? b.max_value : hi];
  const paired = min(-lo, hi);
  const position = (x: bigint) =>
    abs(x) <= paired ? rank(x) : abs(x) + paired;
  function at(j: bigint) {
    if (j <= 2n * paired) return j % 2n ? (j + 1n) / 2n : -(j / 2n);
    return lo === 0n || hi > -lo ? j - paired : paired - j;
  }
  let best = nodes.map((n) =>
    reflected ? origin - n.value : n.value - origin,
  );
  let checkpoint = best,
    improvements = 0;
  const current = () => best;
  const changed = new Set<number>();
  const seen = new Map([[best.join(), true]]);
  type Mode = "reduce" | "probe" | "continuation";
  function attempt(xs: bigint[], mode: Mode = "reduce") {
    if (improvements >= 500 || xs.some((v, i) => v < lo || v > limits[i]))
      return false;
    const i = xs[0] === best[0] ? 1 : 0;
    const better = rank(xs[i]) < rank(best[i]);
    if (!better && mode === "reduce") return false;
    const key = xs.join();
    if (!seen.has(key) || mode === "continuation")
      seen.set(key, evaluate(nest(xs.map(restore), depth), better));
    if (!better || !seen.get(key)) return false;
    best = xs;
    update(xs.map(restore));
    improvements++;
    xs.forEach((v, i) => {
      if (v !== checkpoint[i]) changed.add(i);
    });
    return true;
  }
  function replace(i: number, x: bigint, mode: Mode = "reduce") {
    return x === best[i] || attempt(best.with(i, x), mode);
  }
  function neighbor(i: number, delta: bigint, anchor = best[i]) {
    const j = position(anchor) + delta;
    if (j >= 0n && j <= limits[i] - lo) replace(i, at(j), "probe");
  }
  function lowerOffset() {
    if (changed.size !== 2 || best.includes(0n)) return;
    const base = best;
    const offset = min(abs(base[0]), abs(base[1]));
    for (const sign of lo < 0n ? [1n, -1n] : [1n])
      search(
        (k) =>
          k <= offset &&
          attempt(base.map((x) => sign * (x + (x > 0n ? -k : k)))),
      );
    changed.clear();
    checkpoint = best;
  }
  function duplicates() {
    repeat(current, () => {
      if (best[0] !== best[1] || !best[0]) return;
      attempt([0n, 0n]);
      const x = best[0],
        sign = x < 0n ? -1n : 1n;
      const group = (v: bigint) => attempt([v, v]);
      search((k) => group(sign * (abs(x) >> k)));
      for (const step of [2n, 1n])
        if (best[0]) search((k) => group(best[0] - sign * k * step));
    });
  }
  function trivial() {
    repeat(current, () => {
      replace(0, 0n);
      replace(1, 0n);
    });
  }
  function reorder() {
    const [x, y] = best;
    if (rank(y) >= rank(x)) return;
    if (x <= limits[1]) attempt([y, x]);
    // An invalid donor requires a continuation for each of the
    // generator and primitive spans, even when both probes are equal.
    else
      for (let i = 0; i < 2; i++)
        if (attempt([y, min(1n, limits[1])], "continuation")) break;
  }
  function deletions() {
    const cut = (xs: bigint[]) => {
      if (xs.length && xs[0] > hi) xs = [min(1n, hi)];
      evaluate(nest(xs.map(restore), depth), false, true);
    };
    cut([]);
    cut(best.slice(1));
    cut(best.slice(0, 1));
    for (let w = 8; w > 0; w--) cut(best.slice(w));
  }
  function binary() {
    repeat(current, () => {
      for (const i of [0, 1])
        minimize(
          () => abs(best[i]),
          (v) => {
            if (!replace(i, v) && !(v > 0n && replace(i, -v))) return false;
            lowerOffset();
            return true;
          },
          (v) => replace(i, best[i] < 0n ? -v : v),
        );
    });
  }
  function bisect() {
    repeat(current, () => {
      for (const i of [0, 1]) {
        let a = 0n,
          b = reflected ? 0n : best[i];
        while (b - a > 1n) {
          const mid = (a + b) / 2n;
          if (replace(i, mid)) b = mid;
          else a = mid;
        }
      }
    });
  }
  function transfer() {
    repeat(current, () => {
      const [x, y] = best;
      if (!x || attempt([0n, x + y])) return;
      let low = 0n,
        high = abs(x);
      while (high - low > 1n) {
        const mid = (high + low) / 2n,
          value = x < 0n ? -mid : mid;
        if (attempt([value, x + y - value])) high = mid;
        else low = mid;
      }
    });
  }
  function together() {
    const [x, y] = best,
      sign = x < 0n ? 1n : -1n;
    search((k) => k <= abs(x) && attempt([x + sign * k, y + sign * k]));
  }
  function bump() {
    const [x, y] = best,
      j = position(x);
    if (!j) return;
    if (x < 0n) attempt([-x, -y]);
    const end = limits[1] - lo;
    for (const v of new Set([0n, at(j - 1n)])) {
      attempt([v, y]);
      attempt([v, 0n]);
      if (
        [1n, 2n, 4n].some(
          (k) => position(y) + k <= end && attempt([v, at(position(y) + k)]),
        )
      )
        continue;
      for (let k = 1n; k <= 128n && k <= end; k *= 2n) {
        attempt([v, at(k - 1n)]);
        attempt([v, at(k)]);
      }
      attempt([v, at(end)]);
    }
  }
  function shorten() {
    for (const i of [0, 1]) {
      neighbor(i, 1n);
      replace(i, at(limits[i] - lo), "probe");
    }
  }
  function mutate() {
    best.forEach((v, i) => {
      for (let k = 1n; k <= 5n; k++) {
        neighbor(i, k, v);
        neighbor(i, -k, v);
      }
    });
  }
  function signs() {
    for (const i of [0, 1]) {
      replace(i, 0n);
      if (best[i] < 0n) replace(i, -best[i]);
    }
  }
  return () =>
    schedule(current, [
      duplicates,
      trivial,
      reorder,
      deletions,
      () => {
        attempt([0n, 0n]);
        trivial();
      },
      signs,
      binary,
      bisect,
      lowerOffset,
      transfer,
      together,
      bump,
      shorten,
      mutate,
    ]);
}
