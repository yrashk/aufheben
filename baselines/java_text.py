"""Compare original Java text callbacks with the pinned Python oracle, including F04."""
import argparse
import json
from pathlib import Path
import subprocess

from run import command, DEFAULT, difference, expected, request, ROOT
import oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned oracle environment")
    report = json.loads((ROOT / "properties/reports/java-text.json").read_text())
    cases = [dict(program=dict(kind="text", minimum=0, maximum=m, alphabet=""), seed=0, budget=1)
             for m in (0, 1)]
    for batch in report["batches"]:
        cases.extend(x for x in batch["inputs"] if x["program"]["kind"] == "text")
    rejected = 0
    with subprocess.Popen(command("java", cache), cwd=cache, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        identity = json.loads(worker.stdout.readline())
        if identity["core"] != "0.53.8" or identity["backend"] != "JNA":
            raise RuntimeError(identity)
        for case in cases:
            p = case["program"]
            ref = expected(oracle.record(p, case["seed"], case["budget"]), False, False)
            result = request(worker, case)
            if p.get("alphabet")=="" and p["maximum"]>0:
                if "No valid characters" not in result.get("error", "") or ref != dict(
                        status="pass", trace=[dict(verdict="pass", draws=[""])]):
                    raise RuntimeError((case, ref, result))
                rejected += 1
            elif difference(ref, result) is not None:
                raise RuntimeError((case, difference(ref, result)))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError("Java worker failed")
    print(f"{len(cases)} text cases, {rejected} empty alphabet differences")


if __name__ == "__main__":
    main()
