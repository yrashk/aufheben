"""Reduce a single finite raw choice before callback precision conversion."""
import math

from .engine import Case
from .floats import MASK, bits, domain, real, simplest_positive, wire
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
    return 2*index(abs(x)) + (bits(x) >> 63)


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
    if not abs(best) < 2**53 or node["was_forced"]:
        raise ValueError("unsupported large, nonfinite or forced float shrink")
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

    def attempt(x, mutation=False):
        nonlocal best
        if not valid(x):
            return False
        if bits(x) == bits(best):
            return True
        lower = order(x) < order(best)
        if (not lower and not mutation) or bits(x) in seen:
            return False
        seen.add(bits(x))
        trial = event(x, "shrink")
        accepted = lower and trial["verdict"] == "fail"
        trace.append(dict(trial, accepted=accepted))
        if report:
            report(accepted)
        if accepted:
            best = x
        return accepted

    def reduce():
        attempt(simplest)
        if best:
            attempt(min(nonzero, key=order))
        if bits(best) >> 63:
            attempt(-best)
        if not best:
            return
        sign = math.copysign(1., best)
        start = abs(best)
        for power in range(10, -1, -1):
            scale = 1 << power
            for rounded in (math.floor(start*scale), math.ceil(start*scale)):
                x = rounded/scale
                if index(x) < index(start):
                    attempt(sign*x)
        rank = index(abs(best))
        if rank:
            bisect(rank, lambda i: attempt(sign*decode(i)))
        rest, whole = math.modf(abs(best))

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
        base = order(best)
        for distance in range(1, 6):
            for rank in (base+distance, base-distance):
                i, sign = divmod(rank, 2)
                if 0 <= i < 2**56 or 2**63 <= i < 2**64:
                    x = -decode(i) if sign else decode(i)
                    if order(x) >= order(simplest):
                        attempt(x, mutation=True)
        if bits(best) == before:
            break
    final = event(best, "final")
    trace.append(final)
    return trace, dict(status="fail", draws=final["draws"], blob=blob([best]))
