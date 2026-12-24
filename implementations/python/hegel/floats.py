"""Width-aware floating-point distributions. Raw choices use binary64."""
from math import ceil, floor, inf, isfinite, isnan, nextafter
from struct import pack, unpack

MASK = (1 << 52) - 1


def bits(x, narrow=False):
    try:
        data = pack(">f" if narrow else ">d", x)
    except OverflowError:
        data = pack(">f", inf if x > 0 else -inf)
    return int.from_bytes(data, "big")


def real(n, narrow=False):
    return unpack(">f" if narrow else ">d", n.to_bytes(4 if narrow else 8, "big"))[0]


def wire(x):
    if isfinite(x) and bits(x) != 1 << 63:
        return x
    return ["float", bits(x)]


MAX64 = real(0x7fefffffffffffff)
MAX32 = real(0x7f7fffff, True)


def next_up(x, narrow):
    if x == 0:
        return real(1, narrow)
    return real(bits(x, narrow) + (-1 if x < 0 else 1), narrow)


def simplest_positive(a, b):
    if not isfinite(a) or ceil(a) <= b:
        return float(ceil(a)) if isfinite(a) else a
    # Reversed fractional bits prefer trailing zeros. Keep b's exponent.
    l, h = bits(a), bits(b)
    while h & MASK and (h & (h - 1)) >= l:
        h &= h - 1
    return real(h)


def domain(low, high, snm, allow_nan, allow_infinity):
    if bits(low) == 0 and bits(high) == 1 << 63:
        raise ValueError("empty float interval")
    simplest = (simplest_positive(max(low, snm), high) if low > 0 else
                -simplest_positive(max(-high, snm), -low) if high < 0 else
                high if high == 0 else 0.0)

    def valid(x):
        if isnan(x):
            return allow_nan
        if not isfinite(x) and not allow_infinity:
            return False
        if not low <= x <= high:
            return False
        if x == 0:
            return bits(low) != 0 if bits(x) else bits(high) != 1 << 63
        return abs(x) >= snm

    return simplest, valid


def draw_float(case, p):
    r = case.r
    narrow = p["width"] == 32
    e, m, largest = (127, 23, MAX32) if narrow else (1023, 52, MAX64)
    normal, tiny = 2.0**(1-e), 2.0**(1-e-m)
    low, high = float(p.get("lo", -inf)), float(p.get("hi", inf))
    if narrow and any(real(bits(x, True), True) != x for x in (low, high)):
        raise ValueError("inexact binary32 endpoint")
    if p.get("lo_open"):
        low = next_up(low, narrow)
    if p.get("hi_open"):
        high = -next_up(-high, narrow)
    allow_nan = p.get("allow_nan", low == -inf and high == inf)
    allow_infinity = p.get("allow_infinity", low == -inf or high == inf)
    # Resolve NaN permission before clipping. At width 64 a NaN-enabled
    # domain keeps infinite endpoints even when infinity itself is excluded.
    if not allow_infinity and (narrow or not allow_nan):
        low, high = max(low, -largest), min(high, largest)
    if low > high:
        raise ValueError("empty float interval")
    snm = p.get("snm", tiny if low < normal and high > -normal else normal)

    simplest, valid = domain(low, high, snm, allow_nan, allow_infinity)

    def flip():
        return bool(r.word() >> 63)

    def between(a, b):
        # Inclusive u64 range. A second draw can correct rounding.
        n = b - a + 1
        result, rem = divmod(r.word() * n, 1 << 64)
        if rem > (1 << 64) - n:
            result += (rem + ((r.word()*n) >> 64)) >> 64
        return a + result

    def pick(*xs):
        candidates = {bits(x): x for x in xs if valid(x)}
        return r.pick(list(candidates.values())) if candidates else None

    def signed(sample):
        first = flip()
        for negative in (first, not first):
            a = max(snm, -high if negative else low)
            b = min(MAX64, -low if negative else high)
            if a <= b:
                v = sample(a, b)
                if v is not None:
                    return -v if negative else v

    def band(start, end):
        def magnitude(a, b):
            l, h = bits(max(start, a)), bits(min(end, b))
            if l <= h:
                base = between(l >> 52, h >> 52) << 52
                return real(between(max(base, l), min(base + MASK, h)))
        return signed(magnitude)

    def integer(half):
        def magnitude(a, b):
            shift = 0.5 if half else 0.0
            l = max(0 if half else 1, ceil(a-shift))
            h = min((1 << m)-1 if half else 1 << (m+1), floor(b-shift))
            if l <= h:
                k = l.bit_length() + r.index(h.bit_length()-l.bit_length()+1)
                return between(max(l, (1 << k) >> 1), min(h, (1 << k)-1)) + shift
        return signed(magnitude)

    def edge(near_one):
        def magnitude(a, b):
            l, h = bits(a, narrow), bits(min(b, largest), narrow)
            if near_one:
                one = bits(1.0, narrow)
                span = 1 << (m - 1 - r.index(m))
                sides = [(one, one+span-1), (one-2*span+1, one-1)]
                if flip():
                    sides.reverse()
                for x, y in sides:
                    if max(l,x) <= min(h,y):
                        return real(between(max(l,x), min(h,y)), narrow)
            else:
                first, last = max(1, (l + (1 << m)-1) >> m), h >> m
                if first <= last:
                    v = between(first, last) << m
                    return real(v - (flip() and v > l), narrow)
        return signed(magnitude)

    def fraction():
        decimal = flip()
        q = 10**(1+r.index(8)) if decimal else 2*between(1, 500) + 1
        n = between(1, 100*q if decimal else 300)
        if n % (5 if decimal else q) == 0:
            n += 1
        x = -n/q if flip() else n/q
        if valid(x):
            return x
        if valid(-x):
            return -x
        if isfinite(high-low):
            d = 2*between(1, 500)+1
            return low + (high-low) * (between(1, d-1)/d)

    def successor(x):
        # The binary64 endpoint pool treats the two signed zeros as neighbors.
        if not narrow and bits(x) == 1 << 63:
            return 0.0
        if not x:
            return tiny
        return real(bits(x, narrow) + (-1 if x < 0 else 1), narrow)

    def category(i):
        if i == 0:
            return pick(low, high, successor(low), low+1, high-1, -successor(-high))
        if i == 1:
            return band(normal, nextafter(0.1, 0.0))
        if i == 2:
            return band(tiny, normal-tiny)
        if i == 3:
            return edge(True)
        if i in (4, 5):
            return integer(i == 5)
        if i == 6:
            return band(2.0**e, largest)
        if i in (7, 8):
            k = (1+e)//2 if i == 7 else (1-e)//2
            return band(2.0**(k-(1 if i == 7 else 2)), nextafter(2.0**(k+1), 0.0))
        if i == 9 and allow_nan:
            sign = int(flip()) << 63
            payload = (1 << 51) if flip() else between(1, MASK)
            return real(sign | 0x7ff0000000000000 | payload)
        if i == 10:
            return pick(inf, -inf)
        if i == 11:
            return pick(largest, -largest)
        if i == 12:
            limit = 2.0**(m+1)
            return pick(limit, -limit)
        if i == 13:
            return pick(0.0, -0.0)
        if i == 14:
            return edge(False)
        if i == 15:
            return fraction()

    def sample():
        u, acc = r.unit(), 0.0
        for i, weight in enumerate(r.floats):
            acc += weight
            if u < acc:
                x = category(i)
                if x is not None and valid(x):
                    return x
                break
        if flip():
            x = band(snm, MAX64)
            if x is not None:
                return x
        t = r.unit()
        x = max(low, -MAX64) * (1-t) + min(high, MAX64) * t
        return x if valid(x) else simplest

    if len(case.nodes) < len(case.prefix):
        raw = case.prefix[len(case.nodes)]
        if type(raw) is not float or not valid(raw):
            raw = simplest
    else:
        raw = sample() if r else simplest
    constraints = dict(min_value=wire(low), max_value=wire(high), allow_nan=allow_nan,
                       allow_infinity=allow_infinity, smallest_nonzero_magnitude=snm)
    case.record_node(dict(type="float", value=wire(raw), constraints=constraints, was_forced=False))
    if narrow and isfinite(raw):
        x = real(bits(raw, True), True)
        if not isfinite(x):
            # Map overflow back into the finite interval using the raw mantissa.
            a, b = max(low, -MAX32), min(high, MAX32)
            mapped = a + (b-a)*((bits(raw) & MASK)/MASK)
            if 0 < abs(mapped) < snm:
                mapped = -snm if snm > b else snm
            # Cancellation can discard a small endpoint. Put endpoints
            # first on equality so their zero signs survive the clamp.
            x = real(bits(min(b, max(a, mapped)), True), True)
        return x
    return raw
