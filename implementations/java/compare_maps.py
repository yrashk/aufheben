"""Compare callbacks of public Java maps() and recursive() APIs against the original binding."""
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
    for name in ("java-trees", "java-tree-capacity"):
        data = json.loads((ROOT / "properties/reports" / (name + ".json")).read_text())
        for batch in data["batches"]:
            cases.extend(batch["inputs"])
    cases.append(dict(program=dict(kind="tree", depth=1, leaves=3, lo=0, hi=1),
                      seed=7, budget=1))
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
            kind = {"dict": "java-map", "tree": "java-tree"}[case["program"]["kind"]]
            response = request(native, dict(case, program=dict(case["program"], kind=kind)))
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
    print(f"{len(cases)} Java map and tree cases, {failures} differences")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
