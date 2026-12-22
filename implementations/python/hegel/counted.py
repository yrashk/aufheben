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
    triple = hi <= 10 and not (empty or single or pair) and verdict(p, [3, 0, 0, 0]) == "fail"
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
                three_elements(initial, hi, limit, probe, shorter)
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

    yield from sweep(initial, 1, hi, hi, diverges, {(1, first)})


def two_elements(initial, hi, limit, probe, prior):
    """Minimize a count with two surviving elements, including passing branches."""
    a, b = initial[1:3]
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

    known = {(2, a, 0), (2, 0, b)}
    for args in sweep(initial, 2, hi, limit(2), lambda k: limit(k) != limit(2), known):
        probe(*args)


def sweep(initial, size, hi, bound, diverges, known):
    """Yield the prefix, continuation allowance and acceptance of each probe."""
    zeros = [0]*size
    changed = initial[1:size+1] != zeros

    def elements(values, extra):
        for i in range(size):
            for x in values:
                xs = [size] + zeros
                xs[i+1] = x
                if tuple(xs) not in known:
                    known.add(tuple(xs))
                    yield xs, extra, False

    # Size probes redraw suffixes. Deterministic neighbors can skip known
    # incomplete prefixes. A change to later bounds triggers random repair.
    for _ in range(2 if changed else 1):
        for k in dict.fromkeys((size+1, hi)):
            if size < k <= hi:
                yield [k] + zeros, 16, False
        yield from elements((1, bound), 16)
        for _ in range(6):
            for k in range(size+1, min(hi, size+5)+1):
                if k not in (size+1, hi) and (k != initial[0] or changed):
                    yield [k] + zeros, 0, False
                if diverges(k):
                    for _ in range(5):
                        yield [k], size, False
            yield from elements(range(1, min(5, bound)+1), 0)


def three_elements(initial, hi, limit, probe, shorter):
    """Counts one and two did not fail. Preserve the first three elements."""
    seen = {tuple(initial), *map(tuple, shorter)}
    for _ in range(3):
        seen.add(tuple(probe([2], 16, False)))

    def attempt(xs, accepted=False):
        key = tuple(xs)
        if key not in seen:
            seen.add(key)
            probe(xs, 0, accepted)

    current = [3, *initial[1:4]]
    attempt(current, True)
    for i in range(1, 4):
        attempt(current[:i] + [0] + current[i+1:])

    # Each equal-value group is tried together, including the count.
    # Revisit the count group after simplifying a different duplicate.
    best = current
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
        for x in (2, 4, 3, 7, 8, limit(3)):
            if x <= limit(3):
                xs = [2, 0, 0]
                xs[i] = x
                attempt(xs)
    for args in sweep(initial, 3, hi, limit(3), lambda k: limit(k) != limit(3), seen):
        probe(*args)
