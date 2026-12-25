"""Reduce a single raw choice before callback precision conversion."""
import math

from .engine import Case, key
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

    # Count improvements, not attempts or repeated callback values.
    improvements = 0
    def attempt(x, mutation=False, canonical=False):
        nonlocal best, improvements
        if improvements >= 500:
            return False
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
        if accepted:
            improvements += 1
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


def nan_prefix(nodes):
    return (len(nodes) > 1 and nodes[0]["type"] == "float"
            and math.isnan(node_values(nodes[:1])[0])
            and all(n["type"] == "boolean" for n in nodes[1:])
            and not any(n["was_forced"] for n in nodes))


def shrink_prefix(program, trace, rng, evaluate=None, report=None):
    """Reduce an unforced NaN followed by Boolean choices, including a conditional suffix."""
    best = trace[-1]["choice_nodes"]
    if not nan_prefix(best):
        raise ValueError("unsupported float prefix shrink")

    def run(proposal, phase, extend=False):
        stream = rng.spawn() if extend else None
        if evaluate is None:
            case = Case(stream, node_values(proposal))
            case.strict_prefix = not extend
            return case.event(program, phase)
        consumed = proposal.copy()
        status = evaluate(consumed, phase, stream)
        return dict(phase=phase, verdict=status, choice_nodes=consumed, draws=[])

    def rank(nodes):
        value, *tail = node_values(nodes)
        return len(nodes), order(value), tail

    seen = {key(node_values(best))}

    constraints = best[0]["constraints"]
    tiny = constraints["smallest_nonzero_magnitude"]

    def probe(proposal, canonical=False, extend=False):
        nonlocal best
        value = node_values(proposal[:1])[0]
        if 0 < abs(value) < tiny:
            return False
        identity = key(node_values(proposal))
        # A known longer path proves a strict prefix will run out of
        # choices. An extending probe can still explore another suffix.
        if identity in seen or (not extend and any(
                path[:len(identity)] == identity for path in seen)):
            return False
        trial = run(proposal, "shrink", extend)
        actual = trial["choice_nodes"]
        if trial["verdict"] != "interrupted":
            seen.add(key(node_values(actual)))
        failing = trial["verdict"] == "fail"
        accepted = failing and rank(actual) < rank(best)
        trace.append(dict(trial, accepted=accepted))
        if report:
            report(accepted)
        if accepted or (canonical and failing and rank(actual) == rank(best)):
            best = actual
        return accepted

    for _ in range(5):
        trace.append(dict(run(best, "unreported"), choice_nodes=None))

    def head(value):
        return [dict(best[0], value=wire(value))] + best[1:]

    # Try a group of duplicate true choices before individual nodes.
    if sum(n["value"] for n in best[1:]) > 1:
        probe(best[:1] + [dict(n, value=False) for n in best[1:]])
    probe(head(0.))
    for i in range(1, len(best)):
        if i < len(best) and best[i]["value"]:
            probe(best[:i] + [dict(best[i], value=False)] + best[i+1:])
    for value in (0., 1., MAX64, math.inf, math.nan):
        if not math.isnan(node_values(best[:1])[0]):
            break
        probe(head(value), canonical=math.isnan(value))

    if len(best) > 1 and math.isnan(node_values(best[:1])[0]):
        # Lower the head alone or raise one of the next three flags.
        base = mutation_rank(node_values(best[:1])[0])
        for i in range(1, min(len(best), 4)):
            for value in (0., from_rank(base - 1)):
                if value is None or i >= len(best):
                    continue
                if math.isnan(value):
                    # A tied predecessor permits descending further without
                    # calling the property until a lower rank is reached.
                    if i == 1:
                        from .shrink import search
                        def descend(step):
                            x = from_rank(base-step)
                            return x is not None and (math.isnan(x) or probe(head(x)))
                        search(descend, limit=(1 << 64) - 1)
                    continue
                if i == 1:
                    probe(head(value))
                if i < len(best):
                    candidate = head(value)
                    candidate[i] = dict(candidate[i], value=True)
                    probe(candidate)

        # Increment, then mutate neighboring ranks. Observed attempts
        # are cached by raw bits, even for equivalent public values.
        if from_rank(base + 1) is not None:
            probe(head(from_rank(base + 1)))
            probe(head(from_rank(MAX_RANK)))
        for i in range(1, len(best)):
            if i < len(best):
                probe(best[:i] + [dict(best[i], value=True)] + best[i+1:])
        for distance in range(1, 6):
            for offset in (distance, -distance):
                value = from_rank(base + offset)
                if value is not None:
                    probe(head(value))
    elif len(best) == 1 and math.isnan(node_values(best)[0]):
        # With no suffix left, increment probes can extend the recording.
        # Full replays cannot. Interrupted attempts are never cache hits.
        base = mutation_rank(node_values(best)[0])
        for _ in range(2):  # fast sweep, then confirmation
            for target in (base + 1, MAX_RANK):
                value = from_rank(target)
                if value is not None:
                    probe(head(value), extend=True)
            for _ in range(6):  # stochastic pass retry budget
                for distance in range(1, 6):
                    for offset in (distance, -distance):
                        value = from_rank(base + offset)
                        if value is not None:
                            probe(head(value))
    final = run(best, "final")
    trace.append(final)
    return trace,dict(status="fail",draws=final["draws"],blob=blob(node_values(best)))
