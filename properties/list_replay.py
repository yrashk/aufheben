"""Check the consumed tape after repairing a variable-list sum predicate."""
import argparse
import base64
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from mixed_campaign import payload
from recheck import cases, changed_predicate, h, oracle, ref, replay_difference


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
    # F220. A forced continuation consumes the slot and ignores its value.
    altered = edit(7, b"\x01\x00" + tape[6:])
    reproduced = ref.record(item["program"], item["seed"], altered["blob"])
    if reproduced["result"]["draws"] != run["result"]["draws"]:
        raise ValueError("forced replay changed the counterexample")
    yield "forced early stop", altered, passing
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


def verify(cmd, probes):
    with subprocess.Popen(shlex.split(cmd), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for label, case, expected in probes:
            try:
                check(expected, request(worker, case))
            except ValueError as exc:
                raise ValueError(cmd, label, str(exc)) from exc
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(cmd)
    print(cmd, len(probes), "checks passed", flush=True)


def record(workers, output):
    """Write a success report only after every worker passed every check."""
    from concurrent.futures import ThreadPoolExecutor
    from hashlib import sha256
    root = Path(__file__).parent / "reports"
    names = ["list-multiple-high-before.json", "list-minima-extra.json", "list-extra-boundary.json"]
    probes = list(variants())
    report = dict(inputs=names, sha256={}, request=probes[1][1], failures=0, nonfailures=0,
                  focused=[label for label, _, _ in probes], hegeltest=h.__version__,
                  libhegel=h._native.version(), errors={}, passing_callbacks=sorted(workers),
                  revision=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip())
    for name in names:
        data = (root / name).read_bytes()
        report["sha256"][name] = sha256(data).hexdigest()
        source = json.loads(data)
        if any(source[k] != report[k] for k in ("hegeltest", "libhegel")):
            raise ValueError(f"Oracle version mismatch for {name}")
        for index, (_, case) in enumerate(cases(source, None)):
            run = oracle.record(case["program"], case["seed"], case.get("budget", ref.OPTIONS["test_cases"]))
            if run["result"]["status"] != "fail":
                report["nonfailures"] += 1
                continue
            report["failures"] += 1
            expected = ref.encode(run)
            fixed = changed_predicate(case, run["result"])
            passing = dict(expected, trace=[dict(expected["trace"][-1], verdict="pass")])
            probes.append(((name, index, "original"), dict(fixed, program=ref.encode(case["program"])), expected))
            probes.append(((name, index, "raised"), fixed, passing))
    if not report["failures"]:
        raise ValueError("No failures to replay")
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(lambda cmd: verify(cmd, probes), workers.values()))
    output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", action="append", required=True)
    parser.add_argument("--ids", nargs="+", help="worker IDs in command order for --record")
    parser.add_argument("--record", type=Path, help="also check all 114 inputs and save the replay results")
    args = parser.parse_args()
    if args.record:
        if not args.ids or len(args.ids) != len(args.worker) or len(set(args.ids)) != len(args.ids):
            parser.error("--record requires one distinct ID per worker")
        record(dict(zip(args.ids, args.worker)), args.record)
    elif args.ids:
        parser.error("--ids requires --record")
    else:
        probes = list(variants())
        for cmd in args.worker:
            verify(cmd, probes)


if __name__ == "__main__":
    main()
