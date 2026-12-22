"""Nested shrinking for two root clones with one bounded integer each."""
from .engine import Case, int_node, verdict
from .shrink import shrink
from .wire import blob, node_values


def reduce_pair(p, trace, rng, evaluate, report):
    initial = trace[-1]["choice_nodes"]
    bounds = [n["value"][0]["constraints"] for n in initial]
    best = tuple(n["value"][0]["value"] for n in initial)
    order = [source-1 for op, source, *_ in p.get("steps", []) if op == "int"] or [0, 1]
    if p.get("steps") and p["steps"][:2] != [["clone", 0], ["clone", 0]]:
        raise ValueError("create both siblings before drawing")
    outcomes = {best: "fail"}

    def candidate(i, value):
        leaf = initial[i]["value"][0]
        return dict(initial[i], value=[] if value is None else [dict(leaf, value=value)])

    def replay(pair, phase):
        # A missing root clone interrupts before either child can draw.
        # An empty child interrupts at its position in the draw schedule.
        root = Case(None)
        children = [root.clone() for _ in pair]
        draws = []
        if len(pair) == 2:
            for i in order:
                if pair[i] is None:
                    children[i].record_spans("integer", 0)
                    break
                c = bounds[i]
                children[i].record_node(int_node(c["min_value"], c["max_value"], pair[i]))
                draws.append(pair[i])
        if evaluate:
            # The public property determines its own draw order. Pass the
            # entire candidate, including siblings it may never reach.
            tape = [candidate(i, v) for i, v in enumerate(pair)]
            status = evaluate(tape, phase)
        else:
            status = verdict(p, draws) if len(draws) == 2 else "interrupted"
        trace.append(dict(phase=phase, draws=draws, verdict=status,
                          choice_nodes=None if phase == "unreported" else root.nodes))
        return status

    def decide(accepted):
        trace[-1]["accepted"] = accepted
        if report:
            report(accepted)

    def structural(first=False):
        a, b = best
        # Drop the first child. A known first record predicts exhaustion
        # without invoking the callback. Then try duplicate and block edits.
        prefix = b
        if first:
            # Before any child interrupts, a shorter replay can be
            # predicted by resolving the donor against the first stream.
            lo, hi = bounds[0]["min_value"], bounds[0]["max_value"]
            if not lo <= b <= hi:
                source = max(bounds[1]["min_value"], min(0, bounds[1]["max_value"]))
                prefix = max(lo, min(0, hi))
                if b != source:
                    prefix += (prefix < hi) - (prefix == hi > lo)
        if not any(x == prefix for x, _ in outcomes):
            for _ in range(2):
                replay((b,), "shrink")
                decide(False)
        if a == b:
            replay((None, None), "shrink")
            decide(False)
        for pair in [(None, None), (None, b), (a, None)]:
            replay(pair, "shrink")
            decide(False)

    def descend():
        nonlocal best
        for i, c in enumerate(bounds):
            def splice(value):
                return best[:i] + (value,) + best[i+1:]

            def probe(nodes, phase):
                nonlocal fresh
                values = nodes[0]["value"]
                pair = splice(values[0]["value"] if values else None)
                fresh = pair not in outcomes
                if not fresh:
                    return outcomes[pair]
                status = replay(pair, "shrink")
                if values:
                    outcomes[pair] = status
                return status

            def accept(ok):
                if fresh:
                    decide(ok)

            fresh = False
            spec = dict(kind="integer", lo=c["min_value"], hi=c["max_value"])
            start = [dict(choice_nodes=[candidate(i, best[i])])]
            best = splice(shrink(spec, start, rng, probe, accept, child=True))

    for _ in range(5):
        replay(best, "unreported")
    structural(first=True)
    original = best
    while True:
        before = best
        descend()
        if before == best:
            break
    if best != original:
        # On the next sweep the productive child pass precedes idle passes.
        descend()
        structural()
    replay(best, "final")
    final = trace[-1]
    return trace, dict(status="fail", draws=final["draws"],
                       blob=blob(node_values(final["choice_nodes"])))
