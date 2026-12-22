"""The deterministic case stream and generation distributions, see LICENSE.hegel."""
from math import cos, factorial, log, log2, pi, sqrt, trunc
from functools import lru_cache

MASK = (1 << 64) - 1


def rotate(x, n):
    return ((x << n) | (x >> (64 - n))) & MASK


class Stream:
    def __init__(self, words):
        self.a, self.b, self.c, self.d = words

    @classmethod
    def seeded(cls, seed):
        if type(seed) is not int or not 0 <= seed <= MASK:
            raise ValueError("expected a u64 seed")

        def mix(i):
            x = (seed + i * 0x9e3779b97f4a7c15) & MASK
            x = ((x ^ (x >> 30)) * 0xbf58476d1ce4e5b9) & MASK
            x = ((x ^ (x >> 27)) * 0x94d049bb133111eb) & MASK
            return x ^ (x >> 31)
        return cls(map(mix, range(1, 5)))

    def word(self):
        out = (self.a + rotate((self.a + self.d) & MASK, 23)) & MASK
        t = (self.b << 17) & MASK
        self.c ^= self.a
        self.d ^= self.b
        self.b ^= self.c
        self.a ^= self.d
        self.c ^= t
        self.d = rotate(self.d, 45)
        return out

    def spawn(self):
        return Stream(self.word() for _ in range(4))

    def unit(self):
        return (self.word() >> 11) / (1 << 53)

    def index(self, n):
        high, low = divmod(n * (self.word() >> 32), 1 << 32)
        if low > (1 << 32) - n:
            high += (low + ((n * (self.word() >> 32)) >> 32)) >> 32
        return high

    def pick(self, pool):
        return pool[self.index(len(pool))]

    def coin(self, p):
        return self.word() & 255 >= max(1, min(255, int(256 * (1 - p))))

    def gamma(self, a):
        if a < 1:
            return self.gamma(a + 1) * self.unit() ** (1 / a)
        d = a - 1 / 3
        c = 1 / sqrt(9 * d)
        while True:
            x = sqrt(-2 * log(1 - self.unit())) * cos(2 * pi * self.unit())
            t = 1 + c * x
            if t <= 0:
                continue
            v, u = t * t * t, self.unit()
            if u < 1 - 0.0331*x*x*x*x or log(u) < 0.5*x*x + d*(1-v+log(v)):
                return d*v

    def parameters(self):
        # Always consume both sets of weights, even for a single boolean.
        def weights(shapes):
            values = [self.gamma(a) for a in shapes]
            total = 0.0
            for v in values:
                total += v
            return [v/total for v in values]
        self.ints = weights([0.08, 0.8, 0.12, 2.2])
        self.floats = weights([0.25]*9 + [0.125]*5 + [0.25]*2 + [4.0])

    def large_integer(self, lo, hi):
        u = self.unit()
        endpoint, special, diffuse, _ = self.ints
        if u < endpoint:
            return self.pick(tuple(dict.fromkeys([lo, hi, lo + 1, hi - 1])))
        if u < endpoint + special:
            interesting = pools(lo, hi)[0]
            if interesting:
                return self.pick(interesting)
        if u < endpoint + special + diffuse:
            powers = sorted(x for i in range(1, min(128, (hi - lo).bit_length()) + 1)
                            for x in (-(1 << i), 1 << i) if lo <= x <= hi)
            if powers:
                return self.pick(powers)

        center = max(lo, min(0, hi))
        below, above = center - lo, hi - center
        span = max(below, above)
        a = cdf(-0.5)
        b = cdf(min(span, float.fromhex("0x1.fffffffffffffp1023")) + 0.5)
        sample = inverse(a + self.unit() * (b - a))
        size = trunc(sample) + (sample - trunc(sample) >= 0.5)
        width = min(span.bit_length(), size.bit_length())
        magnitude = 0
        if width:
            floor = 1 << (width - 1)
            room = min(floor - 1, span - floor)
            bits = room.bit_length()
            while True:
                # rand's u8 comes from the low byte of next_u32.
                value = sum(((self.word() >> 32) & 255) << i for i in range(0, bits, 8))
                value &= (1 << bits) - 1
                if value <= room:
                    magnitude = floor + value
                    break
        if magnitude <= below and (magnitude > above or self.word() >> 63):
            return center - magnitude
        return center + magnitude

    def integer(self, lo, hi):
        if lo == hi:
            return lo
        if lo < -(1 << 127) or hi >= 1 << 127:
            return self.large_integer(lo, hi)
        a, b, c = pools(lo, hi)
        u = self.unit()
        if hi - lo < 256:
            if u < min(0.5, 0.01 * len(c)):
                return self.pick(c)
        else:
            endpoint, special, diffuse, _ = self.ints
            if u < endpoint:
                return self.pick((lo, hi, lo + 1, hi - 1))
            if u < endpoint + special and a:
                return self.pick(a)
            if u < endpoint + special + diffuse and b:
                return self.pick(b)
        lower, upper = cdf(lo - 0.5), cdf(hi + 0.5)
        if upper - lower < 1e-13:
            # rand draws an inclusive i128, low word first.
            def draw128():
                return self.word() | (self.word() << 64)
            n = hi - lo + 1
            high, low = divmod(draw128() * n, 1 << 128)
            if low > (1 << 128) - n:
                high += (low + ((draw128() * n) >> 128)) >> 128
            return lo + high
        u = self.unit()
        x = inverse(lower + u * (upper - lower))
        n = trunc(x)
        if abs(x - n) >= 0.5:
            n += 1 if x > 0 else -1
        return max(lo, min(hi, n))


SPECIAL = set(range(9)) | {2**i + d for i in range(4, 14) for d in (-1, 0)}
SPECIAL |= {-n for n in SPECIAL}
SPECIAL |= {x for i in (15, 31, 63) for x in (-(2**i), 2**i - 1)}
BASES = ([2**i for i in range(16, 66)] + [10**i for i in range(5, 20)]
         + [factorial(i) for i in range(9, 21)]
         + [510510, 6469693230, 304250263527210, 32589158477190044730])
DIFFUSE = {s * (n + d) for n in BASES for d in (-1, 0, 1) for s in (-1, 1)}


@lru_cache(512)
def pools(lo, hi):
    a = sorted(x for x in SPECIAL if lo <= x <= hi)
    b = sorted(x for x in DIFFUSE if lo <= x <= hi)
    return a, b, sorted({lo, hi, *a, *b})


def outer(x):
    z = log2(1.0 + abs(x)) / 13.0
    return 0.5 + (-0.5 if x < 0 else 0.5) * (z / sqrt(2 + z*z))


LEFT, RIGHT = outer(-256), outer(256)
DENSITY = 0.35355339059327423 * (1 + (log2(257) / 13)**2 / 2)**-1.5 / (13 * 257 * log(2))
ALPHA = 1 / (512 * DENSITY + (1 - (RIGHT - LEFT)))
BETA = ALPHA * DENSITY * 512
EDGE = ALPHA * LEFT


def cdf(x):
    if x < -256:
        return ALPHA * outer(x)
    if x <= 256:
        return EDGE + BETA * ((x + 256) / 512)
    return EDGE + BETA + ALPHA * (outer(x) - RIGHT)


def inverse(u):
    if EDGE < u < EDGE + BETA:
        return -256 + 512 * ((u - EDGE) / BETA)
    p = u / ALPHA if u <= EDGE else RIGHT + (u - EDGE - BETA) / ALPHA
    y = 13 * ((2*p - 1) / sqrt(2*p*(1-p)))
    return (-1 if y < 0 else 1) * tail_expm1(abs(y) * log(2))


def tail_expm1(v):
    # SunPro reduction for the positive inverse-CDF tail. See LICENSE.expm1.
    k = round(v * 1.4426950408889634)
    hi = v - k * 0.6931471803691238
    lo = k * 1.9082149292705877e-10
    x = hi - lo
    c = hi - x - lo
    h = 0.5 * x * x
    poly = 0.0
    for a in (-2.0109921818362437e-7, 4.008217827329362e-6, -7.936507578674879e-5,
              0.0015873015872548146, -0.03333333333333313, 1.0):
        poly = a + h * poly
    t = 3.0 - poly * 0.5 * x
    e = x * (h * ((poly - t) / (6.0 - x * t)) - c) - c - h
    scale = 2.0 ** k
    if k > 56:
        return (x - e + 1.0) * scale - 1.0
    if k < 20:
        return (x - e + (1.0 - 1.0 / scale)) * scale
    return (x - (e + 1.0 / scale) + 1.0) * scale
