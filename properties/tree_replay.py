"""Exercise recursive draws and independent replay of unshrunk failures."""
import argparse
import base64
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import check, check_envelopes, payload, prefix_payload, reference
from oracle import validate_tree
from recheck import cases, h, ref


def probes(report):
    if (report["hegeltest"], report["libhegel"]) != (h.__version__, h._native.version()):
        raise ValueError("different reference engine")
    for _, case in cases(report, None):
        p = case["program"]
        if p["kind"] != "tree":
            raise ValueError("expected a tree program")
        # Generate one random draw, irrespective of the original campaign budget.
        item = dict(program=p, seed=case["seed"])
        event, blob = reference(item)
        validate_tree(p, dict(event, verdict="pass"), fresh=True)
        replayed, _ = reference(item, blob)
        if difference(event["draws"], replayed["draws"]):
            raise ValueError(("reference replay", case))
        yield dict(item, event=event, blob=blob)


def verify(worker, item):
    case = dict(program=item["program"], seed=item["seed"])
    check(worker, ref.encode(case), item["event"], item["blob"], case)
    check_envelopes(worker, ref.encode(item))
    # An ordinary finish marker is required. A forced third stop is
    # reconstructed by the engine even if the recorded tape ends early.
    n = len(item["event"]["choice_nodes"])
    truncated = prefix_payload(payload(item["blob"]), n - 1)
    blob = base64.b64encode(bytes([0]) + truncated).decode()
    response = request(worker, dict(op="replay", program=ref.encode(item["program"]), blob=blob))
    if item["event"]["choice_nodes"][-1]["was_forced"]:
        if difference(item["event"], response.get("event")) or payload(response["blob"]) != payload(item["blob"]):
            raise ValueError(("missing forced stop", case, response))
    elif not response.get("error"):
        raise ValueError(("missing finish marker", case, response))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--worker", action="append", required=True)
    args = parser.parse_args()
    total = 0
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE,
                                                        stdout=subprocess.PIPE, text=True))
                   for cmd in args.worker]
        for item in probes(json.loads(args.report.read_text())):
            for worker in workers:
                try:
                    verify(worker, item)
                except ValueError as e:
                    raise ValueError(worker.args, str(e)) from e
            total += 1
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(worker.args)
    if not total:
        parser.error("no cases")
    print(total, "tree programs per worker,", len(workers), "workers")


if __name__ == "__main__":
    main()
