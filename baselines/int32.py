"""Compare the original Rust and Clojure bindings at signed int boundaries."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess

from run import DEFAULT, ROOT, PINS, command, difference, expected, request, version
from recheck import cases
import oracle


def check(name, cache, runs, observe=None):
    counts = Counter()
    witnesses = {}
    with subprocess.Popen(command(name, cache), cwd=cache, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        identity = json.loads(worker.stdout.readline())
        if identity["core"] != version(name):
            raise RuntimeError(identity)
        for case, run in runs:
            for replay in (False, True):
                mode = "replay" if replay else "run"
                if replay and run["result"]["status"] != "fail":
                    continue
                payload = dict(case, blob=run["result"]["blob"]) if replay else case
                actual = request(worker, payload)
                if observe:
                    observe(mode, actual, expected(run, False, replay))
                if not replay:
                    seeded = actual
                elif actual == seeded:
                    counts["replay_equals_search"] += 1
                counts[mode] += 1
                diff = difference(expected(run, False, replay), actual)
                if diff is None:
                    counts[mode + "_match"] += 1
                    continue
                key = mode + re.sub(r"\[\d+\]", "[]", diff[0])
                counts[key] += 1
                witnesses.setdefault(key, dict(request=payload, field=diff[0],
                                                oracle=diff[1], actual=diff[2]))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(name)
    return dict(identity=identity, revision=PINS[name], counts=counts, witnesses=witnesses)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned Python oracle")
    data = json.loads((ROOT / "properties/reports/clojure-int32.json").read_text())
    inputs = [case for _, case in cases(data, ["int32-window"])]
    if len(inputs) != 160:
        raise RuntimeError("missing boundary cases")
    inputs.append(dict(program=dict(kind="integer", lo=0, hi=256, fail_at=256),
                       seed=2416530330386448247, budget=31))
    runs = [(x, oracle.record(x["program"], x["seed"], x["budget"])) for x in inputs]
    report = {name: check(name, cache, runs) for name in ("rust", "clojure")}
    print(json.dumps(report, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
