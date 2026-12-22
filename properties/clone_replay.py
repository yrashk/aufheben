"""Check cloned streams under schedule changes and incompatible replay."""
import argparse
from collections import Counter
from contextlib import ExitStack, redirect_stderr
from io import StringIO
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
import oracle
from recheck import cases, replay_difference
import reference as ref


def edits(p, event):
    steps = p["steps"]
    # The last step in each family draws an integer from a child.
    op, stream = steps[-1]
    assert op == "int" and stream > 0
    yield "exhausted", steps + [steps[-1]], None
    yield "wrong-type", steps[:-1] + [["boolean", stream]], None
    if steps[-2] == steps[-1]:
        yield "wrong-first", steps[:-2] + [["boolean", stream], steps[-1]], None
    # Reorder two independent draws without changing clone creation order.
    pos = 0
    for i, (op, source) in enumerate(steps[:-1]):
        if op == "clone":
            continue
        other, child = steps[i+1]
        if other != "clone" and child != source:
            draws = event["draws"].copy()
            draws[pos], draws[pos+1] = draws[pos+1], draws[pos]
            yield "rescheduled", steps[:i] + [steps[i+1], steps[i]] + steps[i+2:], draws
            break
        pos += 1


def check(run, workers, counts):
    event = run["trace"][-1]
    p = run["program"]
    blob = run["result"]["blob"]
    for label, steps, draws in edits(p, event):
        program = dict(p, steps=steps)
        with redirect_stderr(StringIO()):
            try:
                reproduced = ref.record(program, run["seed"], blob)["result"]
            except ref.h.DidNotReproduce:
                if draws is not None:
                    raise
            else:
                if draws is None or reproduced.get("draws") != draws:
                    raise ValueError(("oracle", label, program, blob, reproduced))
        req = dict(op="replay", blob=blob, program=ref.encode(program))
        for worker in workers:
            result = request(worker, req)
            if draws is None:
                diff = "error" not in result
            else:
                expected = dict(trace=[dict(event, draws=draws)], result=run["result"])
                diff = replay_difference(ref.encode(expected), result)
            if diff:
                raise ValueError((worker.args, label, req, result, diff))
        counts[label] += 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path)
    parser.add_argument("--worker", action="append", required=True)
    args = parser.parse_args()
    ref.corpus(seeds=())
    counts = Counter()
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), text=True,
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)) for cmd in args.worker]
        for path in args.reports:
            report = json.loads(path.read_text())
            if (report["hegeltest"], report["libhegel"]) != ("0.6.1", "0.53.8"):
                parser.error("wrong oracle version")
            families = ["clone-failures", "clone-shrink", "clone-window", "clone-siblings",
                        "clone-sibling-window", "clone-pair", "clone-pair-nested",
                        "clone-pair-positive", "clone-pair-negative", "clone-pair-window",
                        "clone-pair-above", "clone-pair-below", "clone-pair-wide", "clone-pair-grid"]
            for _, case in cases(report, families):
                run = oracle.record(case["program"], case["seed"], case["budget"])
                if run["result"]["status"] == "fail":
                    check(run, workers, counts)
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(worker.args)
    if not (counts["rescheduled"] or counts["wrong-first"]):
        parser.error("no rescheduled or wrong-first replay checks")
    print(f"{dict(counts)} per worker, {len(workers)} workers")


if __name__ == "__main__":
    main()
