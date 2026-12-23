"""Run a fixed set of oracle-checked replay probes on named workers."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from reference import h


def run(description, probes, verify, label):
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument("--worker", action="append", nargs=2, required=True, metavar=("ID", "CMD"))
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error("duplicate worker")
    items = list(probes())
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(), revision=revision,
                  examples=items, workers={})
    for key, cmd in args.worker:
        failures = {}
        with subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True) as worker:
            for item in items:
                failure = verify(worker, item)
                if failure:
                    failures[item[label]] = failure
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(cmd)
        report["workers"][key] = failures
        print(key, len(items)-len(failures), "/", len(items), list(failures)[:2], flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    if any(report["workers"].values()):
        raise SystemExit(1)
