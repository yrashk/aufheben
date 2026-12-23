"""Reduction of a counted integer sequence with a minimum count of up to ten."""
from .engine import int_node, verdict
from .wire import blob


def shrink_counted(p, trace, rng):
    hi = p["hi"]
    initial = trace[-1]["draws"]
    n = initial[0]
    empty = verdict(p, [0]) == "fail"
    size = next((k for k in range(1, min(n, 10)+1) if verdict(p, [k] + [0]*k) == "fail"), None)
    unit = (not empty and p["kind"] == "counted-sum" and initial[1] > 0
            and verdict(p, [1, 1]) == "fail")
    if unit:
        size = 1
    if p["lo"] != 0 or (not empty and (hi > 10 or size is None)):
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

        if size >= 2:
            shorter = []
            for k in range(1, size):
                shorter.append(probe([k, *initial[1:k+1]], 0, False))
                shorter.extend(probe([k], 16, False) for _ in range(3))
            best = [size] + [0]*size
            if n > size:
                shorter.append(probe([size, *initial[1:size+1]], 0, True))
            if size == 2:
                two_elements(initial, hi, limit, probe, shorter)
            else:
                many_elements(initial, size, hi, limit, probe, shorter)
        else:
            for xs, extra, accepted in one_element(initial, hi, lambda k: p.get("sized"), int(unit)):
                probe(xs, extra, accepted)
            best = [1, int(unit)]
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
        # Stochastic passes retry after overruns, up to ten dry attempts.
        for _ in range(6):
            for count in range(2, min(hi, 6)):
                if count != n:
                    yield count, False


def one_element(initial, hi, diverges, minimum=0):
    """After zero passes, yield prefix, continuation allowance and acceptance."""
    n, first = initial[:2]
    if n > 1:
        yield [1, first], 0, True
    if first:
        yield [1, 0], 0, False

    yield from finish_single(initial, hi, diverges, minimum)


def finish_single(initial, hi, diverges, minimum):
    n, first = initial[:2]
    if minimum == 1 and first > 1:
        # Removing the count leaves a short tape. A previously completed
        # packet with that count lets the cache predict the overrun.
        if first != n:
            for _ in range(2):
                yield [first], 0, False
        yield [1, 1], 0, True
    yield from sweep(initial, 1, hi, hi, diverges, {(1, first)}, minimum)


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


def sweep(initial, size, hi, bound, diverges, known, minimum=0):
    """Yield the prefix, continuation allowance and acceptance of each probe."""
    suffix = [minimum]*size
    changed = initial[1:size+1] != suffix

    def elements(values, extra):
        for i in range(size):
            for x in values:
                xs = [size] + suffix
                xs[i+1] = x
                if tuple(xs) not in known:
                    known.add(tuple(xs))
                    yield xs, extra, False

    # Size probes redraw suffixes. Deterministic neighbors can skip known
    # incomplete prefixes. A change to later bounds triggers random repair.
    for _ in range(2 if changed else 1):
        for k in dict.fromkeys((size+1, hi)):
            if size < k <= hi:
                yield [k] + suffix, 16, False
        yield from elements((min(minimum+1, bound), bound), 16)
        for _ in range(6):
            for delta in range(1, 6):
                k = size+delta
                if k <= hi:
                    if k not in (size+1, hi) and (k != initial[0] or changed):
                        yield [k] + suffix, 0, False
                    if diverges(k):
                        for _ in range(5):
                            yield [k], size, False
                # Alternate shorter and longer neighbors at each distance.
                k = size-delta
                if size >= 3 and k > 0:
                    xs = [k]+[0]*k
                    if tuple(xs) not in known:
                        known.add(tuple(xs))
                        yield xs, 0, False
            yield from elements(range(minimum+1, min(minimum+5, bound)+1), 0)


def many_elements(initial, size, hi, limit, probe, prior):
    """After the coarse pass, shrink equal values, spans and shorter counts."""
    seen = {tuple(initial), *map(tuple, prior)}
    def attempt(xs, accepted=False):
        key = tuple(xs)
        if key not in seen:
            seen.add(key)
            probe(xs, 0, accepted)

    def zeros(n):
        return [n] + [0]*n

    best = [size, *initial[1:size+1]]
    for i in range(1, size+1):
        attempt(best[:i] + [0] + best[i+1:])

    # Retry equal-value groups in first-occurrence order after improvements.
    while True:
        before = best
        for x in dict.fromkeys(best):
            if not x or best.count(x) < 2:
                continue
            if x == size:
                for k in (size//2, size-2, size-1):
                    attempt([k if v == size else v for v in best[:k+1]])
            if best[1:].count(x) >= 2:
                best = [size] + [0 if v == x else v for v in best[1:]]
                attempt(best, True)
        if before == best:
            break
    for i in range(1, size+1):
        best = best[:i] + [0] + best[i+1:]
        attempt(best, True)

    # A previously completed tape with this prefix predicts an overrun.
    for i in range(max(1,size-8), size):
        xs = zeros(size-1)[:i+1]
        if not any(t[:len(xs)] == tuple(xs) for t in seen):
            attempt(xs)
    # Integer search, followed by the bind-deletion binary search.
    masked = size - (1 << (size.bit_length()-1))
    for k in (1, masked, size//2, size//3, size//5, size//7, size//10, size-2, size-1):
        if k:
            attempt(zeros(k))
    k = size//2
    while k < size:
        attempt(zeros(k))
        k = max(k+1, (size+k)//2)

    # Redistribute the count into a later choice, then lower and bump.
    for i in range(1, min(8,size)):
        k = size//2
        while k < size:
            if i <= k and size-k <= limit(size):
                xs = zeros(k)
                xs[i] = size-k
                attempt(xs)
            k = max(k+1, (size+k)//2)
    for i in range(1, min(size, 4)):
        for x in (2, 4, 3, 7, 8, limit(size)):
            if x <= limit(size):
                xs = zeros(size-1)
                xs[i] = x
                attempt(xs)
    for args in sweep(initial, size, hi, limit(size), lambda k: limit(k) != limit(size), seen):
        probe(*args)
