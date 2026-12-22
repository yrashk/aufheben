"""Compare both generated and reduced report cases across native workers."""
import argparse
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import subprocess

from conformance import compare, request
from differential import h, oracle, ref


def cases(report, families):
    for batch in report["batches"]:
        if families and batch["family"] not in families:
            continue
        for finding in batch["findings"]:
            yield "reduced", finding["reduced"]
        for case in batch["inputs"]:
            yield "generated", case


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path)
    parser.add_argument("--family", action="append")
    parser.add_argument("--worker", action="append", required=True, help="quoted command, repeatable")
    args = parser.parse_args()
    versions = h.__version__, h._native.version()
    if versions != ("0.6.1", "0.53.8"):
        parser.error("wrong oracle versions")
    inputs = []
    for path in args.reports:
        report = json.loads(path.read_text())
        if (report["hegeltest"], report["libhegel"]) != versions:
            parser.error(f"{path} uses a different oracle")
        inputs.extend(cases(report, args.family))
    if not inputs:
        parser.error("no selected inputs")
    failures = 0
    with ExitStack() as stack:
        workers = []
        for command in args.worker:
            worker = stack.enter_context(subprocess.Popen(
                shlex.split(command), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True))
            workers.append((command, worker))
        for origin, case in inputs:
            budget = case.get("budget", ref.OPTIONS["test_cases"])
            run = oracle.record(case["program"], case["seed"], budget)
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            payload = ref.encode(dict(case, budget=budget))
            for command, worker in workers:
                diff = compare(expected, request(worker, payload))
                if diff:
                    print(json.dumps(dict(worker=command, origin=origin, case=case, difference=diff)),
                          flush=True)
                    failures += 1
        for command, worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(f"worker failed: {command}")
    reduced = sum(origin == "reduced" for origin, _ in inputs)
    print(f"{len(inputs)-reduced} generated, {reduced} reduced, {len(workers)} workers, "
          f"{failures} differences")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
