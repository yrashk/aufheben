"""Reduce a single raw choice before callback precision conversion."""
import math

from .engine import Case
from .floats import MASK, MAX64, bits, domain, real, simplest_positive, wire
from .wire import blob, node_values


def fraction(exponent, mantissa):
    # Reverse only fractional digits. This permutation is its own inverse.
    n = min(52, 1075-exponent)
    if n <= 0:
        return mantissa
    mask = (1 << n)-1
    return (mantissa & ~mask) | int(f"{mantissa & mask:0{n}b}"[::-1], 2)


def index(x):
    if x < 2**56 and x.is_integer():
        return int(x)
    exponent, mantissa = divmod(bits(x), 1 << 52)
    if exponent == 2047:
        return bits(x) | (1 << 63)
    rank = exponent-1023 if exponent >= 1023 else 2046-exponent
    return (1 << 63) | (rank << 52) | fraction(exponent, mantissa)


def decode(i):
    if i < 1 << 63:
        return float(i & ((1 << 56)-1))
    rank = (i >> 52) & 2047
    if rank == 2047:
        return real(i & ((1 << 63)-1))
    exponent = rank+1023 if rank <= 1023 else 2046-rank
    return real((exponent << 52) | fraction(exponent, i & MASK))


def order(x):
    if math.isnan(x):
        return 2 * ((1 << 64) - 1)
    return 2*index(abs(x)) + (bits(x) >> 63)


# The two infinities follow the last finite rank. NaN offsets toggle
# the quiet bit so the canonical quiet NaN is first in the payload range.
INFINITY_RANK = 2 * index(math.inf)
MAX_RANK = INFINITY_RANK + 1 + (1 << 53)


def mutation_rank(x):
    # NaN payloads tie in the shrink order but have distinct neighbors.
    if not math.isnan(x):
        return order(x)
    payload = (bits(x) & MASK) ^ (1 << 51)
    return INFINITY_RANK + 2 + 2 * payload + (bits(x) >> 63)


def from_rank(rank):
    i, sign = divmod(rank, 2)
    if i > INFINITY_RANK // 2:
        offset = i - INFINITY_RANK // 2 - 1
        payload = offset ^ (1 << 51)
        if not payload or payload > MASK:
            return None
        return real((sign << 63) | bits(math.inf) | payload)
    if not (0 <= i < 2**56 or 2**63 <= i):
        return None
    return -decode(i) if sign else decode(i)


def bisect(high, probe):
    if probe(0):
        return
    low = 0
    while high-low > 1:
        mid = (low+high)//2
        if probe(mid):
            high = mid
        else:
            low = mid


def shrink_float(program, trace, evaluate, report):
    node, = trace[-1]["choice_nodes"]
    best, = node_values([node])
    if node["was_forced"]:
        raise ValueError("unsupported forced float shrink")
    c = node["constraints"]
    low, high = (real(v[1]) if isinstance(v, list) else v for v in (c["min_value"], c["max_value"]))
    snm = c["smallest_nonzero_magnitude"]
    simplest, valid = domain(low, high, snm, c["allow_nan"], c["allow_infinity"])
    nonzero = [sign*simplest_positive(max(a, snm), b)
               for sign, a, b in [(1, low, high), (-1, -high, -low)] if max(a, snm) <= b]
    seen = {bits(best)}

    def event(x, phase):
        if evaluate:
            nodes = [dict(node, value=wire(x))]
            return dict(phase=phase, verdict=evaluate(nodes, phase), choice_nodes=nodes, draws=[])
        return Case(None, [x]).event(program, phase)

    for _ in range(5):
        trace.append(dict(event(best, "unreported"), choice_nodes=None))

    def attempt(x, mutation=False, canonical=False):
        nonlocal best
        if not valid(x):
            return False
        if bits(x) == bits(best):
            return True
        lower = order(x) < order(best)
        if (not lower and not mutation and not canonical) or bits(x) in seen:
            return False
        seen.add(bits(x))
        trial = event(x, "shrink")
        accepted = lower and trial["verdict"] == "fail"
        trace.append(dict(trial, accepted=accepted))
        if report:
            report(accepted)
        # A reproducing canonical NaN replaces a tied scalar tape
        # without incrementing the improvement count.
        if accepted or (canonical and trial["verdict"] == "fail"):
            best = x
        return accepted

    def reduce():
        attempt(simplest)
        if best:
            attempt(min(nonzero, key=order))
        if math.isnan(best):
            if not attempt(MAX64) and not attempt(math.inf):
                attempt(math.nan, canonical=True)
                return
        if best == -math.inf:
            attempt(math.inf)
        if math.isinf(best):
            attempt(math.copysign(MAX64, best))
        if bits(best) >> 63:
            attempt(-best)
        if not best:
            return
        sign = math.copysign(1., best)
        start = abs(best)
        if math.isfinite(start) and start >= 2**53:
            from .shrink import search
            # Large magnitudes use saturating signed 128-bit intermediates.
            limit = (1 << 127) - 1
            base = min(int(start), limit)
            search(lambda k: k < 127 and attempt(sign * float(base >> k)))
            base = min(int(abs(best)), limit)
            floor = math.ceil(max(0., low if sign > 0 else -high))
            for stride in (2, 1):
                def subtract(n):
                    value = base - stride*n
                    return value >= floor and attempt(sign * float(value))
                search(subtract, limit=(1 << 64) - 1)
        elif math.isfinite(start):
            for power in range(10, -1, -1):
                scale = 1 << power
                for rounded in (math.floor(start*scale), math.ceil(start*scale)):
                    x = rounded/scale
                    if index(x) < index(start):
                        attempt(sign*x)
        rank = index(abs(best))
        if rank:
            bisect(rank, lambda i: attempt(sign*decode(i)))
        if not math.isfinite(best):
            return
        rest, whole = math.modf(abs(best))
        # The integer-ratio pass shifts an odd mantissa in u128.
        # A shift of 128 is unavailable. Smaller shifts discard high
        # bits, then the search interprets the numerator as signed.
        if whole >= 2**127:
            whole = int(whole) % (1 << 128)
            if whole >= 1 << 127:
                return

        def integral(n):
            before = bits(best)
            attempt(sign*(n+rest))
            return bits(best) != before

        if whole:
            bisect(int(whole), integral)

    while True:
        before = bits(best)
        reduce()
        if bits(best) != before:
            continue
        # Higher adjacent ranks can fail without improving the current tape.
        base = mutation_rank(best)
        # The increment pass tries the successor and the maximum index
        # before local mutations. An invalid successor stops that pass.
        start = order(simplest)
        successor = from_rank(base + 1)
        if successor is not None and valid(successor):
            attempt(successor, mutation=True)
            maximum = from_rank(start + MAX_RANK)
            if maximum is not None:
                attempt(maximum, mutation=True)
        for distance in range(1, 6):
            for rank in (base+distance, base-distance):
                x = from_rank(rank)
                if x is not None and rank >= start:
                    attempt(x, mutation=True)
        if bits(best) == before:
            break
    final = event(best, "final")
    trace.append(final)
    return trace, dict(status="fail", draws=final["draws"], blob=blob([best]))
