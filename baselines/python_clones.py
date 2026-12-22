"""Run the original Python binding's clone API on two actual worker threads."""
from concurrent.futures import ThreadPoolExecutor
from importlib.metadata import version
import json
import os
import sys
from threading import Barrier

if not sys.flags.isolated:
    raise RuntimeError("run with python -I python_clones.py")
os.environ["HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES"] = "1"
import hegel as h
from hegel import generators as g


class Found(Exception):
    pass


def probe(pool, seed, reverse, blob=None):
    observations, calls = [], []

    def prop(tc):
        a, b = tc.clone(), tc.clone()
        gate = Barrier(2, timeout=10)

        def draw(child):
            gate.wait()
            return child.draw(g.integers(0, 10))

        order = [b, a] if reverse else [a, b]
        futures = [pool.submit(draw, child) for child in order]
        parent = tc.draw(g.integers(0, 10))
        x, y = [f.result() for f in futures]
        values = [parent, y, x] if reverse else [parent, x, y]
        calls.append(values)
        raise Found(values)

    with h.observe(observations.append):
        try:
            h.run(prop, seed=seed, test_cases=1, database=None, reproduce_blob=blob,
                  phases=[h.Phase.generate], observability_phases=[h.Phase.generate])
        except Found as failure:
            values, = failure.args
        else:
            raise ValueError("missing failure")
    if not calls or any(call != values for call in calls):
        raise ValueError(("inconsistent draws", seed, calls))
    if blob is not None:
        if len(calls) != 1:
            raise ValueError(("replay count", len(calls)))
        return values
    cases = [o for o in observations if isinstance(o, h.TestCaseObservation)]
    a, b, parent = cases[-1].metadata.choice_nodes
    if [parent["value"], a["value"][0]["value"], b["value"][0]["value"]] != values:
        raise ValueError(("creation order", seed, values))
    return dict(seed=seed, values=values, calls=len(calls), blob=cases[-1].metadata.reproduction_blob)


def main():
    if version("hegeltest") != "0.6.1" or h._native.version() != "0.53.8":
        raise RuntimeError("unexpected reference version")
    runs = []
    with ThreadPoolExecutor(max_workers=2) as pool:
        for seed in [0, 1, 2, 42, 65537, 2**63-1, 2**63, 2**64-1]:
            case = probe(pool, seed, False)
            if case != probe(pool, seed, True):
                raise ValueError(("order changed result", case))
            for reverse in [False, True]:
                if probe(pool, seed, reverse, case["blob"]) != case["values"]:
                    raise ValueError(("replay", case))
            runs.append(case)
    print(json.dumps(dict(hegeltest=version("hegeltest"), libhegel=h._native.version(),
                          workers=2, submission_orders=2, runs=runs), indent=2))


if __name__ == "__main__":
    main()
