// Ordered integer passes. The order of unsuccessful attempts is observable.
export function search(tryStep: (step: bigint) => boolean) {
  let k = 1n;
  while (tryStep(k)) k = k < 5n ? k + 1n : 2n * k;
  if (k <= 5n) return;
  let a = k / 2n,
    b = k;
  while (b - a > 1n) {
    const mid = (a + b) / 2n;
    if (tryStep(mid)) a = mid;
    else b = mid;
  }
}
function* factors(x: bigint) {
  for (let d = 2n; d <= 1000n && d * d <= x; d++) {
    if (x % d === 0n) {
      yield d;
      while (x % d === 0n) x /= d;
    }
  }
  if (x > 1n) yield x;
}
export function minimize(current: () => bigint, attempt: (x: bigint) => boolean, prefix = attempt) {
  attempt(0n);
  attempt(1n);
  const initial = current(),
    size = BigInt(initial.toString(2).length);
  search((k) => k < size && attempt(initial % (1n << (size - k))));
  const base = current();
  const width = base.toString(2).length;
  if (base > 255n) {
    attempt(base >> BigInt(width - 8));
    attempt(base & 255n);
  }
  while (current() > 0n) {
    const before = current();
    search((k) => attempt(before >> k));
    for (const d of [3n, 5n, 7n, 10n]) if (current() >= d) attempt(current() / d);
    for (const d of factors(current())) if (d > 7n) attempt(current() / d);
    for (const radix of [10n, 2n]) {
      const n = current();
      for (let power = radix; power < n && n % power === 0n; power *= radix) {
        if (n % (power * radix) !== 0n) {
          attempt(power);
          break;
        }
      }
    }
    for (const step of [2n, 1n]) {
      const base = current();
      search((k) => base >= k * step && attempt(base - k * step));
    }
    if (before === current()) break;
  }
  const distance = current();
  const bits = distance.toString(2).length;
  if (distance <= 255n) return;
  for (let keep = 2, step = 1; keep < bits; keep += step) {
    if (prefix(distance >> BigInt(bits - keep))) break;
    if (keep >= 8 && (keep & (keep - 1)) === 0) step = keep / 2;
  }
}
export function rank(x: bigint) {
  return x > 0n ? 2n * x - 1n : -2n * x;
}
export function shrink(
  initial: bigint,
  lo: bigint,
  hi: bigint,
  evaluate: (x: bigint, eligible: boolean) => boolean,
  deleteLeaf?: () => void,
) {
  const reflected = hi < 0n;
  const origin = reflected ? hi : lo > 0n ? lo : 0n;
  const restore = (x: bigint) => reflected ? origin - x : origin + x;
  initial = reflected ? origin - initial : initial - origin;
  hi = reflected ? hi - lo : hi - origin;
  lo = reflected ? 0n : lo - origin;
  const outcomes = new Map([[initial, true]]);
  let best = initial;
  function replace(x: bigint, mode: "reduce" | "probe" | "inspect" = "reduce") {
    if (x === best) return true;
    if (x < lo || x > hi) return false;
    const better = rank(x) < rank(best);
    if (!better && mode === "reduce") return false;
    const eligible = better && mode !== "inspect";
    if (!outcomes.has(x)) outcomes.set(x, evaluate(restore(x), eligible));
    if (eligible && outcomes.get(x)) {
      best = x;
      return true;
    }
    return false;
  }
  function neighbor(delta: bigint, anchor: bigint) {
    const paired = -lo < hi ? -lo : hi;
    const distance = anchor < 0n ? -anchor : anchor;
    const j = (distance <= paired ? rank(anchor) : distance + paired) + delta;
    if (j < 0n || j > hi - lo) return;
    const x = j <= 2n * paired
      ? (j % 2n ? (j + 1n) / 2n : -(j / 2n))
      : (hi > -lo ? j - paired : paired - j);
    replace(x, "probe");
  }
  function bisect() {
    let a = 0n, b = reflected ? 0n : best;
    while (b - a > 1n) {
      const mid = (a + b) / 2n;
      if (replace(mid)) b = mid;
      else a = mid;
    }
  }
  function mutate() {
    const anchor = best;
    for (let i = 1n; i <= 5n; i++) {
      neighbor(i, anchor);
      neighbor(-i, anchor);
    }
  }
  let passes: Array<() => void> = [
    () => replace(0n),
    () => { if (best < 0n) replace(-best); },
    () => minimize(
      () => best < 0n ? -best : best,
      (v) => replace(v) || (v > 0n && replace(-v)),
      (v) => replace(best < 0n ? -v : v),
    ),
    // Bind deletion and individual minimization both use this search.
    bisect, () => {
      const before = best;
      bisect();
      if (before === best && best !== 0n) replace(best > 0n ? best - 1n : best + 1n, "inspect");
    },
    () => {
      neighbor(1n, best);
      replace(hi > -lo ? hi : lo, "probe");
    },
    mutate,
  ];
  if (deleteLeaf) passes.splice(1, 0, deleteLeaf);
  for (;;) {
    const improved: typeof passes = [], idle: typeof passes = [];
    for (const pass of passes) {
      const before = best;
      let previous: bigint;
      do {
        previous = best;
        pass();
      } while (pass !== mutate && previous !== best);
      (best === before ? idle : improved).push(pass);
    }
    if (!improved.length) return restore(best);
    passes = improved.concat(idle);
  }
}
