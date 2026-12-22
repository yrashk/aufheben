"""Reproduce F48 and F49 using the original Java, Rust and Python bindings."""
import argparse
import json
from pathlib import Path
import subprocess

from run import command, DEFAULT, difference, request, ROOT
import oracle

TREE = dict(kind="tree", depth=1, leaves=3, lo=0, hi=1)


def check_spans(worker):
    def draw(kind):
        program = dict(TREE, leaves=1, kind=kind)
        return request(worker, dict(program=program, seed=9, budget=11))

    diff = difference(draw("tree"), draw("tree-mapped"))
    print("Rust span control", diff)
    if diff != (".trace[10].draws[0]", 0, 1):
        raise RuntimeError("unexpected Rust span behavior")


def probe(name, cache, cases):
    with subprocess.Popen(command(name, cache), cwd=cache, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        identity = json.loads(worker.stdout.readline())
        if identity["core"] != "0.53.8":
            raise RuntimeError(identity)
        programs = {name: TREE}
        if name == "java":
            programs.update(direct=dict(kind="retry-probe", extra=False),
                            extra=dict(kind="retry-probe", extra=True))
        results = {}
        for label, program in programs.items():
            result = request(worker, dict(program=program, seed=7, budget=1))
            value = result["trace"][0]["draws"][0]
            if result != dict(status="pass", trace=[dict(verdict="pass", draws=[value])]):
                raise RuntimeError(result)
            results[label] = value
        if name == "rust":
            check_spans(worker)
        traces = [request(worker, case) for case in cases]
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(name)
        return results, traces


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned oracle environment")
    event, = oracle.record(TREE, 7, 1)["trace"]
    python, = event["draws"]
    cases = []
    for name in ("java-trees", "java-tree-capacity"):
        report = json.loads((ROOT / "properties/reports" / (name + ".json")).read_text())
        for batch in report["batches"]:
            cases.extend(batch["inputs"])
    java, left = probe("java", cache, cases)
    rust, right = probe("rust", cache, cases)
    for case, a, b in zip(cases, left, right, strict=True):
        if "error" in a or difference(a, b) is not None:
            raise RuntimeError((case, difference(a, b)))
    print(len(cases), "Java and Rust tree cases matched")
    results = dict(python=python, **java, **rust)
    print(json.dumps(results))
    return int(results != dict(python=0, extra=0, direct=[0, 0], java=[0, 0], rust=[0, 0]))


if __name__ == "__main__":
    raise SystemExit(main())
