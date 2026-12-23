"""Keep a program and seed fixed while crossing the copy scheduler's warm-up."""
import json
from pathlib import Path
import sys

BUDGETS = (1, 9, 10, 11, 12, 13, 24)


def programs():
    yield dict(kind="dependent", lo=-3, hi=3)
    yield dict(kind="dependent", lo=2**53, hi=2**53 + 1)
    yield dict(kind="filter", lo=0, hi=1, divisor=2)
    yield dict(kind="flatmap", lo=0, hi=3)
    yield dict(kind="list", lo=-1, hi=1, minimum=2, maximum=2)
    yield dict(kind="list", lo=0, hi=0, minimum=2, maximum=3)
    yield dict(kind="sequence", element=dict(kind="boolean"), minimum=0, maximum=2)
    yield dict(kind="sequence", element=dict(kind="sample", values=["x", "x", "y"]),
               minimum=2, maximum=3)
    yield dict(kind="permutation", values=["a", "a", "b"])
    yield dict(kind="subsequence", values=["a", "a", "b"], minimum=1, maximum=3)
    yield dict(kind="dict", values=["a", "b"], minimum=1, maximum=2)
    yield dict(kind="dict", values=["a", "b", "c"], minimum=1, maximum=2)


def cases():
    for program in programs():
        for budget in BUDGETS:
            yield dict(program=program, seed=42, budget=budget)
    for suppress in (False, True):
        yield dict(program=dict(kind="filter", lo=0, hi=0, divisor=2, suppress_filter=suppress),
                   seed=42, budget=1)


if __name__ == "__main__":
    from reference import h
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
