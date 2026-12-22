"""Check the same reduced witness repeatedly in one worker, including after warm-up."""
import argparse
import json
from pathlib import Path
import subprocess
import time

from conformance import DEFAULT_WORKER, compare, request


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repeat", type=int, default=5000)
    parser.add_argument("--worker", nargs=argparse.REMAINDER, default=DEFAULT_WORKER)
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("repeat must be positive")
    report = json.loads((Path(__file__).parent / "reports/repeatability.json").read_text())
    case = report["case"]
    with subprocess.Popen(args.worker, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, encoding="utf-8") as worker:
        for i in range(args.repeat):
            # Leave time for background compilation even on fast workers.
            if i and i % 100 == 0:
                time.sleep(0.05)
            diff = compare(report, request(worker, case))
            if diff:
                raise SystemExit(json.dumps(dict(request=i + 1, case=case, difference=diff)))
    if worker.returncode:
        raise SystemExit("worker failed")
    print(f"Stable over {args.repeat} requests")


if __name__ == "__main__":
    main()
