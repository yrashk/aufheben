"""Measure a heuristic against an arithmetic lower bound, independently of ports."""
import json
import sys
from functools import lru_cache
from pathlib import Path

import oracle
from differential import SALT_ORDER, exercise, h


def nearest(p):
    threshold = p.get("fail_through", p["fail_at"])
    distance = abs(threshold)
    return (1 if threshold > 0 else -1) * (distance + (-distance) % p["multiple_of"])


class Search:
    def check(self, case):
        return self.evaluate(json.dumps(case))

    @staticmethod
    @lru_cache(maxsize=2048)
    def evaluate(key):
        case = json.loads(key)
        p = case["program"]
        result = oracle.record(p, case["seed"], case["budget"])["result"]
        if result["status"] == "fail":
            actual, = result["draws"]
            if abs(actual) > abs(nearest(p)):
                return dict(category="local minimum", nearest=nearest(p), actual=actual)


if __name__ == "__main__":
    seed, count, family = 6421527793, 128, "wide-residue"
    salt = (seed + SALT_ORDER.index(family) * 0x9e3779b97f4a7c15) % 2**64
    batch = exercise(Search(), family, salt, count, vary_budget=True)
    report = dict(seed=seed, cases=count, control=False, batches=[batch],
                  hegeltest=h.__version__, libhegel=h._native.version(),
                  comparison="Distance from the mathematical minimum, not a worker disagreement")
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2) + "\n")
