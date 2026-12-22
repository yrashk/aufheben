"""Reduction of a counted integer sequence with a minimum count of up to three."""
from .engine import int_node, verdict
from .wire import blob


def shrink_counted(p, trace, rng):
    hi = p["hi"]
    initial = trace[-1]["draws"]
    n = initial[0]
    empty = verdict(p, [0]) == "fail"
    single = not empty and hi <= 10 and verdict(p, [1, 0]) == "fail"
    pair = not (empty or single) and hi <= 10 and verdict(p, [2, 0, 0]) == "fail"
    triple = hi == 3 and n == 3 and not (empty or single or pair)
    if p["lo"] != 0 or not (empty or single or pair or triple):
        raise ValueError("unsupported counted predicate")

    def event(xs, phase, accepted=False):
        status = verdict(p, xs) if len(xs) == xs[0]+1 else "interrupted"
        limit = hi // max(1, xs[0]) if p.get("sized") else hi
        nodes = [int_node(0, limit if i else hi, x) for i, x in enumerate(xs)]
        entry = dict(phase=phase, draws=xs, choice_nodes=nodes, verdict=status)
        if phase == "shrink":
            entry["accepted"] = accepted
        trace.append(entry)

    for _ in range(5):
        trace.append(dict(trace[-1], phase="unreported", choice_nodes=None))

    if not empty:
        event([0], "shrink")

        def limit(k):
            return hi // max(1, k) if p.get("sized") else hi

        def probe(xs, extra, accepted):
            if extra:
                child = rng.spawn()
                child.parameters()
                needed = xs[0]+1-len(xs)
                xs = xs + [child.integer(0, limit(xs[0])) for _ in range(min(needed, extra))]
            event(xs, "shrink", accepted)
            return xs

        if pair or triple:
            shorter = [probe([1, initial[1]], 0, False)]
            shorter.extend(probe([1], 16, False) for _ in range(3))
            if n > 2:
                shorter.append(probe([2, *initial[1:3]], 0, pair))
            if triple:
                three_elements(initial, limit, probe, shorter)
                best = [3, 0, 0, 0]
            else:
                two_elements(initial, hi, limit, probe, shorter)
                best = [2, 0, 0]
        else:
            for xs, extra, accepted in one_element(initial, hi, lambda k: p.get("sized")):
                probe(xs, extra, accepted)
            best = [1, 0]
        event(best, "final")
        return trace, dict(status="fail", draws=best, blob=blob(best))

    for xs, accepted in reductions(initial):
        event(xs, "shrink", accepted)
    for count, extend in neighbors(n, hi):
        xs = [count]
        if extend:
            child = rng.spawn()
            child.parameters()
            limit = hi // count if p.get("sized") else hi
            xs.extend(child.integer(0, limit) for _ in range(min(16, count)))
        event(xs, "shrink")
    event([0], "final")
    return trace, dict(status="fail", draws=[0], blob=blob([0]))


def reductions(initial):
    n = initial[0]
    # The coarse alternative pass tests zero on small choices without
    # accepting its probe. Zeroing the count changes the callback shape.
    if 0 < n <= 10:
        yield [0], False
    elif n > 10:
        for i, x in enumerate(initial):
            if 0 < x <= 10:
                yield initial[:i]+[0]+initial[i+1:], False
        best = initial
        for x in dict.fromkeys(initial):
            if x and initial.count(x) > 1:
                if x == n:
                    break
                best = [0 if v == x else v for v in best]
                yield best, True
        yield [0], True


def neighbors(n, hi):
    # A main-loop improvement restarts the sweep. Size probes draw a
    # fresh suffix, while ordinary neighbor probes have no spare choices.
    for _ in range(2 if n > 10 else 1):
        if hi:
            for count in dict.fromkeys((1, hi)):
                yield count, True
        # Stochastic passes retry after overruns, up to six dry attempts.
        for _ in range(6):
            for count in range(2, min(hi, 6)):
                if count != n:
                    yield count, False


def one_element(initial, hi, diverges):
    """After zero passes, yield prefix, continuation allowance and acceptance."""
    n, first = initial[:2]
    if n > 1:
        yield [1, first], 0, True
    if first:
        yield [1, 0], 0, False

    # Adopting the cached zero element requires another sweep. A prefix
    # that asks for random choices still executes even if it was seen.
    known = {0, first}
    for _ in range(2 if first else 1):
        for count in dict.fromkeys((2, hi)):
            if 2 <= count <= hi:
                yield [count, 0], 16, False
        for x in (1, hi):
            if x not in known:
                known.add(x)
                yield [1, x], 16, False
        for _ in range(6):
            for count in range(2, min(hi, 6)+1):
                # Skip prefixes known to require more than two choices.
                if count not in (2, hi) and (count != n or first != 0):
                    yield [count, 0], 0, False
                if diverges(count):
                    # A changed element constraint warrants random suffix
                    # attempts. Each runs out of space at the second draw.
                    for _ in range(5):
                        yield [count], 1, False
            for x in range(1, min(hi, 5)+1):
                if x not in known:
                    known.add(x)
                    yield [1, x], 0, False


def two_elements(initial, hi, limit, probe, prior):
    """Minimize a count with two surviving elements, including passing branches."""
    n, a, b = initial[:3]
    seen = {xs[1] for xs in prior if xs[0] == 1}
    if a:
        probe([2, 0, b], 0, False)
    if b:
        probe([2, a, 0], 0, False)

    def shorter(x):
        if x <= limit(2) and x not in seen:
            seen.add(x)
            probe([1, x], 0, False)

    if a == 2:
        shorter(1)
    if a and b:
        probe([2, 0, 0], 0, True)
    # Deletion and redistribution try 0 and 1. Lower-and-bump tries
    # relative offsets 1, 2, 4, then powers of two and their predecessors.
    for x in (0, 1, 2, 4, 3, 7, 8, limit(2)):
        shorter(x)

    known = [{0, a}, {0, b}]
    def element(i, x, extra):
        if x not in known[i]:
            known[i].add(x)
            xs = [2, 0, 0]
            xs[i+1] = x
            probe(xs, extra, False)

    for _ in range(2 if a or b else 1):
        for k in dict.fromkeys((3, hi)):
            if 3 <= k <= hi:
                probe([k, 0, 0], 16, False)
        for i in range(2):
            for x in (1, limit(2)):
                element(i, x, 16)
        for _ in range(6):
            for k in range(3, min(hi, 7)+1):
                if k not in (3, hi) and (k != n or a or b):
                    probe([k, 0, 0], 0, False)
                if limit(k) != limit(2):
                    for _ in range(5):
                        probe([k], 2, False)
            for i in range(2):
                for x in range(1, min(5, limit(2))+1):
                    element(i, x, 0)


def three_elements(initial, limit, probe, shorter):
    """Count and elements bounded by three. Counts one and two did not fail."""
    seen = {tuple(initial), *map(tuple, shorter)}
    for _ in range(3):
        seen.add(tuple(probe([2], 16, False)))

    def attempt(xs, accepted=False):
        key = tuple(xs)
        if key not in seen:
            seen.add(key)
            probe(xs, 0, accepted)

    for i in range(1, 4):
        attempt(initial[:i] + [0] + initial[i+1:])

    # Each equal-value group is tried together, including the count.
    # Revisit the count group after simplifying a different duplicate.
    best = initial
    for _ in range(2):
        if 3 in best[1:]:
            for n in (1, 2):
                attempt([n if x == 3 else x for x in best[:n+1]])
        duplicate = next((x for x in best[1:] if x and best[1:].count(x) > 1), None)
        if duplicate is None:
            break
        best = [3] + [0 if x == duplicate else x for x in best[1:]]
        attempt(best, True)
    if all(best):
        attempt([3, 0, 0, best[3]], True)
    attempt([3, 0, 0, 0], True)

    # Chunk deletion can expose an incomplete prefix. Previously completed
    # prefixes let the shrinker predict that overrun without a callback.
    if not any(xs[:2] == (2, 0) for xs in seen):
        attempt([2, 0])
    attempt([2, 0, 0])
    attempt([1, 0])
    if limit(3) >= 2:
        attempt([1, 2])
    for i in (1, 2):
        xs = [2, 0, 0]
        xs[i] = 1
        attempt(xs)
    for i in (1, 2):
        for x in range(2, limit(3)+1):
            xs = [2, 0, 0]
            xs[i] = x
            attempt(xs)
    for values in ((1, limit(3)), range(2, limit(3))):
        for i in range(1, 4):
            for x in values:
                xs = [3, 0, 0, 0]
                xs[i] = x
                attempt(xs)
