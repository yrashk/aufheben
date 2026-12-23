import type { Generator, TestCase } from "./index.js";

function profile(target: number, arity: number, tail: number, depth: number) {
  const grow = 0.95;
  if (!depth) return { boundary: 0, middle: tail, reachable: 1 };
  const level = (x: number) => 1 - grow + grow * arity * x;
  let lo = (1 - tail) / (1 - tail * arity),
    hi = level(lo),
    boundary = 0;
  while (hi < target && boundary < Math.min(depth, 4096)) {
    const next = level(hi);
    if (next - hi < 1e-9) break;
    lo = hi;
    hi = next;
    boundary++;
  }
  if (hi <= target) return { boundary, middle: grow, reachable: hi };
  if (lo >= target) return { boundary, middle: tail, reachable: lo };
  return {
    boundary,
    middle: tail + (grow - tail) * ((target - lo) / (hi - lo)),
    reachable: target,
  };
}

// Each top-level draw has its own retries. Completed branches teach
// later decisions how many children the user's callback usually draws.
export function recursiveValue<T>(
  tc: TestCase,
  leaf: Generator<T>,
  branch: (next: () => T) => T,
  maxDepth: number,
  maxLeaves: number,
): T {
  const retry = Symbol("leaf budget");
  const target =
    maxLeaves >= 2 && tc.span("raw-boolean", () => tc.boolean(0.75)) ? tc.targetSize(maxLeaves) : 1;
  let children = 0,
    branches = 0,
    reprices = 0;
  const arity = () => (0.5 + children) / (0.25 + branches);
  for (let attempt = 0; attempt < 9; attempt++) {
    const budget = Math.max(1, Math.floor(target / 2 ** attempt));
    const price = (n = Math.max(2, Math.min(budget, 2 ** 32))) =>
      Math.min(0.95, (n - 1) / (n * Math.max(1, arity() + attempt) - 1));
    const initial = price();
    let leaves = 0;
    const subtree = (depth: number): T => {
      let q = 0;
      if (depth < maxDepth) {
        if (budget === 1) q = price();
        else {
          const tail = price(2),
            { boundary, middle } = profile(budget, arity(), tail, maxDepth);
          q = depth < boundary ? 0.95 : depth === boundary ? middle : tail;
        }
      }
      if (tc.span("raw-boolean", () => (q === 0 ? tc.forcedTreeStop(q) : tc.boolean(q)))) {
        let count = 0;
        const result = branch(() => {
          count++;
          return subtree(depth + 1);
        });
        branches++;
        children += count;
        return result;
      }
      if (leaves >= maxLeaves) throw retry;
      leaves++;
      return tc.draw(leaf);
    };
    try {
      const value = subtree(0);
      const mispriced =
        budget === 1
          ? price() - initial > 0.05
          : leaves * 2 < budget && budget <= 2 * profile(budget, arity(), 0, maxDepth).reachable;
      if (!tc.reprice(mispriced, reprices >= 2)) return value;
      reprices++;
    } catch (e) {
      if (e !== retry) throw e;
    }
  }
  return tc.interrupt();
}
