// SplitMix64 initialization, xoshiro256++ case streams and Hegel's
// bounded integer distribution. See LICENSE.hegel.
export const mask = (1n << 64n) - 1n;
function rot(x: bigint, k: bigint) {
  return ((x << k) & mask) | (x >> (64n - k));
}
export class Stream {
  private a: bigint;
  private b: bigint;
  private c: bigint;
  private d: bigint;
  floatWeights: number[] = [];
  private weights: number[] = [];
  private constructor(next: () => bigint) {
    this.a = next();
    this.b = next();
    this.c = next();
    this.d = next();
  }
  static seeded(seed: bigint) {
    if (seed < 0n || seed > mask) throw new RangeError("expected a u64 seed");
    return new Stream(() => {
      seed = (seed + 0x9e3779b97f4a7c15n) & mask;
      let x = seed;
      x = ((x ^ (x >> 30n)) * 0xbf58476d1ce4e5b9n) & mask;
      x = ((x ^ (x >> 27n)) * 0x94d049bb133111ebn) & mask;
      return x ^ (x >> 31n);
    });
  }
  word() {
    const out = (this.a + rot((this.a + this.d) & mask, 23n)) & mask;
    const t = (this.b << 17n) & mask;
    this.c ^= this.a;
    this.d ^= this.b;
    this.b ^= this.c;
    this.a ^= this.d;
    this.c ^= t;
    this.d = rot(this.d, 45n);
    return out;
  }
  unit() {
    return Number(this.word() >> 11n) / 2 ** 53;
  }
  private gamma(a: number): number {
    if (a < 1) return this.gamma(a + 1) * this.unit() ** (1 / a);
    const d = a - 1 / 3,
      c = 1 / Math.sqrt(9 * d);
    for (;;) {
      const x = Math.sqrt(-2 * Math.log(1 - this.unit())) * Math.cos(2 * Math.PI * this.unit());
      const t = 1 + c * x;
      if (t <= 0) continue;
      const v = t * t * t,
        u = this.unit();
      if (u < 1 - 0.0331 * x * x * x * x || Math.log(u) < 0.5 * x * x + d * (1 - v + Math.log(v)))
        return d * v;
    }
  }
  // Branches inherit the current distributions and consume four words
  // from their own parent. Only a new case samples fresh distributions.
  branch() {
    const child = new Stream(() => this.word());
    child.weights = this.weights;
    child.floatWeights = this.floatWeights;
    return child;
  }
  spawn() {
    const child = new Stream(() => this.word());
    const weights = [0.08, 0.8, 0.12, 2.2].map((a) => child.gamma(a));
    const sum = weights.reduce((a, b) => a + b, 0);
    child.weights = weights.map((v) => v / sum);
    // Every case consumes the float parameters, even for integers.
    const floats = Array.from({ length: 17 }, (_, i) =>
      child.gamma(i === 16 ? 4 : i >= 9 && i < 14 ? 0.125 : 0.25),
    );
    const total = floats.reduce((a, b) => a + b, 0);
    child.floatWeights = floats.map((x) => x / total);
    return child;
  }
  coin(p: number) {
    return Number(this.word() & 255n) >= Math.max(1, Math.min(255, Math.floor(256 * (1 - p))));
  }
  private pick(pool: bigint[]) {
    return pool[this.index(pool.length)];
  }
  index(length: number) {
    const n = BigInt(length),
      m = 1n << 32n;
    const product = () => n * (this.word() >> 32n);
    const x = product(),
      low = x % m;
    return Number((x + (low > m - n ? product() >> 32n : 0n)) >> 32n);
  }
  // Beyond signed 128-bit bounds Hegel samples a bit width, then
  // fills its lower bits with independent bytes, rejecting overshoots.
  private large(lo: bigint, hi: bigint) {
    const [e, s, d] = this.weights,
      u = this.unit();
    if (u < e) return this.pick([...new Set([lo, hi, lo + 1n, hi - 1n])]);
    if (u < e + s) {
      const [pool] = pools(lo, hi);
      if (pool.length) return this.pick(pool);
    }
    if (u < e + s + d) {
      const powers: bigint[] = [];
      const count = Math.min(128, (hi - lo).toString(2).length);
      for (let i = 1; i <= count; i++) {
        const v = 1n << BigInt(i);
        if (lo <= -v && -v <= hi) powers.unshift(-v);
        if (lo <= v && v <= hi) powers.push(v);
      }
      if (powers.length) return this.pick(powers);
    }
    const center = lo > 0n ? lo : hi < 0n ? hi : 0n;
    const below = center - lo,
      above = hi - center;
    const span = below > above ? below : above;
    const a = cdf(-0.5),
      b = cdf(Math.min(Number.MAX_VALUE, Number(span)) + 0.5);
    const size = Math.round(inverse(a + this.unit() * (b - a)));
    if (size < 1) {
      this.word();
      return center;
    }
    const bits = span.toString(2).length;
    const width = Math.min(bits, Math.floor(Math.log2(size)) + 1);
    const floor = 1n << BigInt(width - 1);
    const room = width === bits ? span - floor : floor - 1n;
    const n = room === 0n ? 0 : room.toString(2).length;
    let x: bigint;
    do {
      x = 0n;
      for (let i = 0; i < n; i += 8) x |= ((this.word() >> 32n) & 255n) << BigInt(i);
      x = BigInt.asUintN(n, x);
    } while (x > room);
    const magnitude = floor + x;
    return magnitude <= below && (magnitude > above || (this.word() & 0x8000000000000000n) !== 0n)
      ? center - magnitude
      : center + magnitude;
  }
  integer(lo: bigint, hi: bigint) {
    if (lo === hi) return lo;
    if (lo < -(1n << 127n) || hi >= 1n << 127n) return this.large(lo, hi);
    const [a, b, c] = pools(lo, hi);
    const u = this.unit();
    if (hi - lo < 256n) {
      if (u < Math.min(0.5, 0.01 * c.length)) return this.pick(c);
    } else {
      const [endpoint, special, diffuse] = this.weights;
      if (u < endpoint) return this.pick([lo, hi, lo + 1n, hi - 1n]);
      if (u < endpoint + special && a.length) return this.pick(a);
      if (u < endpoint + special + diffuse && b.length) return this.pick(b);
    }
    const lower = cdf(Number(lo) - 0.5),
      upper = cdf(Number(hi) + 0.5);
    if (upper - lower < 1e-13) {
      const product = () => (this.word() | (this.word() << 64n)) * n;
      const n = hi - lo + 1n,
        m = 1n << 128n,
        x = product();
      return lo + ((x + (x % m > m - n ? product() >> 128n : 0n)) >> 128n);
    }
    const x = inverse(lower + this.unit() * (upper - lower));
    let v = Math.trunc(x);
    if (Math.abs(x - v) >= 0.5) v += Math.sign(x);
    return BigInt(v) < lo ? lo : BigInt(v) > hi ? hi : BigInt(v);
  }
}

const special = new Set<bigint>(),
  diffuse = new Set<bigint>();
for (let i = 0n; i <= 8n; i++) {
  special.add(i);
  special.add(-i);
}
for (let i = 4n; i <= 13n; i++)
  for (const x of [2n ** i - 1n, 2n ** i]) {
    special.add(x);
    special.add(-x);
  }
for (const i of [15n, 31n, 63n]) {
  special.add(-(2n ** i));
  special.add(2n ** i - 1n);
}
const bases = [510510n, 6469693230n, 304250263527210n, 32589158477190044730n];
for (let i = 16n; i <= 65n; i++) bases.push(2n ** i);
for (let i = 5n; i <= 19n; i++) bases.push(10n ** i);
for (let i = 1n, f = 1n; i <= 20n; i++) {
  f *= i;
  if (i >= 9n) bases.push(f);
}
for (const b of bases)
  for (const x of [b - 1n, b, b + 1n]) {
    diffuse.add(x);
    diffuse.add(-x);
  }
const cache = new Map<string, bigint[][]>();
function pools(lo: bigint, hi: bigint) {
  const key = lo + "," + hi;
  const previous = cache.get(key);
  if (previous) return previous;
  const sorted = (xs: Set<bigint>) =>
    [...xs].filter((x) => x >= lo && x <= hi).sort((a, b) => Number(a - b));
  const a = sorted(special),
    b = sorted(diffuse);
  const result = [a, b, sorted(new Set([lo, hi, ...a, ...b]))];
  if (cache.size >= 512) cache.clear();
  cache.set(key, result);
  return result;
}
function outer(x: number) {
  const z = Math.log2(1 + Math.abs(x)) / 13;
  return 0.5 + Math.sign(x) * 0.5 * (z / Math.sqrt(2 + z * z));
}
const left = outer(-256),
  right = outer(256);
const density =
  (0.35355339059327423 * (1 + (Math.log2(257) / 13) ** 2 / 2) ** -1.5) / (13 * 257 * Math.LN2);
const alpha = 1 / (512 * density + (1 - (right - left))),
  beta = alpha * density * 512,
  edge = alpha * left;
function cdf(x: number) {
  if (x < -256) return alpha * outer(x);
  if (x <= 256) return edge + beta * ((x + 256) / 512);
  return edge + beta + alpha * (outer(x) - right);
}
function inverse(u: number) {
  if (u > edge && u < edge + beta) return -256 + 512 * ((u - edge) / beta);
  const p = u <= edge ? u / alpha : right + (u - edge - beta) / alpha;
  const y = 13 * ((2 * p - 1) / Math.sqrt(2 * p * (1 - p)));
  return Math.sign(y) * Math.expm1(Math.abs(y) * Math.LN2);
}
