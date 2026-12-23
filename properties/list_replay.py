"""Check the consumed tape after repairing a variable-list sum predicate."""
import argparse
import base64
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from mixed_campaign import payload
from recheck import changed_predicate, oracle, ref, replay_difference


def variants():
    report = Path(__file__).parent / "reports/list-multiple-high-before.json"
    item = json.loads(report.read_text())["batches"][0]["findings"][0]["reduced"]
    run = oracle.record(item["program"], item["seed"], item["budget"])
    expected = ref.encode(run)
    fixed = changed_predicate(item, run["result"])
    tape = payload(fixed["blob"])
    # Three continue/integer pairs followed by an optional stop.
    if tape[:4] != (7).to_bytes(4, "little") or tape[-2:] != b"\x01\x00":
        raise ValueError("Unexpected F163 tape")
    passing = dict(expected, trace=[dict(expected["trace"][-1], verdict="pass")])

    def edit(n, records):
        data = b"\0" + n.to_bytes(4, "little") + records
        return dict(fixed, blob=base64.b64encode(data).decode())

    yield "original", dict(fixed, program=item["program"]), expected
    yield "raised threshold", fixed, passing
    yield "unused suffix", edit(8, tape[4:] + b"\x01\x01"), passing
    yield "missing stop", edit(6, tape[4:-2]), None
    yield "forced early stop", edit(7, b"\x01\x00" + tape[6:]), None
    yield "narrowed bounds", dict(fixed, program=dict(fixed["program"], hi=2)), None
    yield "removed predicate", dict(fixed, program={k: v for k, v in fixed["program"].items()
                                                   if k != "fail_at"}), None


def check(expected, response):
    if expected is None:
        if not response.get("error"):
            raise ValueError(("expected rejection", response))
    else:
        diff = replay_difference(expected, response)
        if diff:
            raise ValueError(diff)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", action="append", required=True)
    args = parser.parse_args()
    cases = list(variants())
    for cmd in args.worker:
        with subprocess.Popen(shlex.split(cmd), text=True, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as worker:
            for label, case, expected in cases:
                try:
                    check(expected, request(worker, case))
                except ValueError as exc:
                    raise ValueError(cmd, label, str(exc)) from exc
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(cmd)
        print(cmd, len(cases), "checks passed", flush=True)


if __name__ == "__main__":
    main()
