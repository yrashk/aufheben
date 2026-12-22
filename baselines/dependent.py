"""Find the earliest divergence on a two-value dependent interval."""
import argparse
import json
from pathlib import Path

from int32 import DEFAULT, check, oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("Use the pinned Python oracle")
    program = dict(kind="dependent", lo=0, hi=1)
    runs = [(dict(program=program, seed=0, budget=n), oracle.record(program, 0, n))
            for n in range(1, 13)]
    results = {}
    for name in ("clojure", "elixir", "erlang"):
        budgets = []

        def capture(mode, actual, expected):
            if mode != "run" or "error" in actual:
                raise ValueError(actual)
            if actual != expected:
                budgets.append(len(expected["trace"]))

        result = check(name, cache, runs, capture)
        result["divergent_budgets"] = budgets
        results[name] = result
    print(json.dumps(results, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
