"""Reduction of a counted integer sequence when the empty sequence fails."""
from .engine import int_node, verdict
from .wire import blob


def shrink_empty(p, trace, rng):
    hi = p["hi"]
    initial = trace[-1]["draws"]
    n = initial[0]
    if p["lo"] != 0 or verdict(p, [0]) != "fail":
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
