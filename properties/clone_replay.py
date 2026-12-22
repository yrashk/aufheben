"""Check cloned streams under schedule changes and incompatible replay."""
import argparse
from collections import Counter
from copy import deepcopy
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
    op, stream = steps[-1][:2]
    assert op == "int" and stream > 0
    yield "exhausted", steps + [steps[-1]], None
    # The last choice belongs to a child. Check the clone tag in both
    # directions, and exhaustion at the root after all prior draws succeeded.
    child = 1 + sum(step[0] == "clone" for step in steps)
    yield "integer-as-child", steps[:-1] + [["clone", stream], ["int", child]], None
    yield "missing-sibling", steps + [["clone", 0], ["int", child]], None
    first = next(i for i, step in enumerate(steps) if step[0] == "clone")
    yield "child-as-integer", steps[:first] + [["int", steps[first][1]]], None
    yield "wrong-type", steps[:-1] + [["boolean", stream]], None
    if steps[-2][:2] == steps[-1][:2]:
        yield "wrong-first", steps[:-2] + [["boolean", stream], steps[-1]], None
    # Scalar chains use the program bounds instead of a step override.
    scalar = all(step[0] == "clone" for step in steps[:-1])
    if len(steps[-1]) == 4 or scalar:
        lo, hi = steps[-1][2:] or (p["lo"], p["hi"])
        yield "wider", steps[:-1] + [["int", stream, lo, hi+1]], event["draws"]
        # Exclude the recorded value while keeping the new range nonempty.
        x = event["draws"][-1]
        excluded = [lo, x-1] if x > lo else [x+1, max(hi, x+1)]
        yield "excluded", steps[:-1] + [["int", stream, *excluded]], None
    # Reorder two independent draws without changing clone creation order.
    pos = 0
    for i, (op, source, *_) in enumerate(steps[:-1]):
        if op == "clone":
            continue
        other, child = steps[i+1][:2]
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
                replayed = ref.record(program, run["seed"], blob)
                reproduced = replayed["result"]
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
                # Explicit reproduction omits choice observations in the
                # pinned frontend. Project only the edited constraint from
                # the final generated tree, checking actual draws above.
                final = dict(event, draws=draws)
                if label == "wider":
                    final = deepcopy(final)
                    streams = [iter(final["choice_nodes"])]
                    for op, source, *_ in steps:
                        node = next(streams[source])
                        if op == "clone":
                            streams.append(iter(node["value"]))
                    node["constraints"]["max_value"] = steps[-1][-1]
                expected = dict(trace=[final], result=run["result"])
                diff = replay_difference(ref.encode(expected), result)
            if diff:
                raise ValueError((worker.args, label, req, result, diff))
        counts[label] += 1


def stream_cases(report):
    for _, case in cases(report, None):
        if case["program"]["kind"] == "streams":
            yield case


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
            for case in stream_cases(report):
                run = oracle.record(case["program"], case["seed"], case["budget"])
                if run["result"]["status"] == "fail":
                    check(run, workers, counts)
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(worker.args)
    if not (counts["rescheduled"] or counts["wrong-first"] or counts["wider"]):
        parser.error("no rescheduled, wrong-first or widened replay checks")
    print(f"{dict(counts)} per worker, {len(workers)} workers")


if __name__ == "__main__":
    main()
