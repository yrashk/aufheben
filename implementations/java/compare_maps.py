"""Compare callbacks of both Java maps() APIs, separate from the portable dict oracle."""
import argparse
from contextlib import ExitStack
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "baselines"))
from run import command, DEFAULT, difference, request


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    args = parser.parse_args()
    cache = args.cache.resolve()
    cases = [dict(program=dict(kind="dict", values=["a", "b"], minimum=2, maximum=2),
                  seed=42, budget=2)]
    for name in ("java-collections", "java-dict-capacity"):
        data = json.loads((ROOT / "properties/reports" / (name + ".json")).read_text())
        for batch in data["batches"]:
            cases.extend(x for x in batch["inputs"] if x["program"]["kind"] == "dict")
    with ExitStack() as stack:
        def start(argv, cwd):
            return stack.enter_context(subprocess.Popen(
                argv, cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True))

        original = start(command("java", cache), cache)
        identity = json.loads(original.stdout.readline())
        if identity["core"] != "0.53.8" or identity["backend"] != "JNA":
            raise RuntimeError(identity)
        native = start([HERE / "worker.sh"], HERE)
        failures = 0
        for case in cases:
            expected = request(original, case)
            response = request(native, dict(case, program=dict(case["program"], kind="java-map")))
            actual = dict(status=response["result"]["status"],
                          trace=[dict(draws=e["draws"], verdict=e["verdict"]) for e in response["trace"]])
            diff = difference(expected, actual)
            if diff is not None:
                print(json.dumps(dict(case=case, difference=diff)))
                failures += 1
        for worker in (original, native):
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("worker failed")
    print(f"{len(cases)} Java map cases, {failures} differences")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
