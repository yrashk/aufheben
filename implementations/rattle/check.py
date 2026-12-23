"""Compare draw values only. The compiled sampler never reads a fixture."""
import argparse
import json
from pathlib import Path
import subprocess


def frozen():
    root = Path(__file__).resolve().parents[2] / "fixtures"
    for name in ("fixtures.json", "extra.json"):
        for run in json.loads((root / name).read_text())["runs"]:
            p = run["program"]
            if p == {"kind": "boolean"} or (
                set(p) == {"kind", "lo", "hi"} and p["kind"] == "integer"
                and isinstance(p["lo"], int) and isinstance(p["hi"], int)
                and -255 <= p["lo"] <= p["hi"] <= 255 and p["hi"] - p["lo"] < 256
            ):
                yield run


def fresh():
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "properties"))
    from oracle import record
    from reference import g, h
    programs = []
    salt = 1452057

    def collect(tc):
        if tc.draw(g.booleans()):
            lo = tc.draw(g.integers(-255, 255))
            hi = tc.draw(g.integers(lo, min(lo + 255, 255)))
            p = dict(kind="integer", lo=lo, hi=hi)
        else:
            p = dict(kind="boolean")
        seed = tc.draw(g.integers(0, 2**64 - 1)) ^ salt
        budget = tc.draw(g.sampled_from([1, 2, 7, 31, 64]))
        programs.append((p, seed, budget))

    h.run(collect, seed=salt, database=None, phases=[h.Phase.generate],
          print_blob=False, test_cases=256)
    for p, seed, budget in programs:
        yield record(p, seed, budget)


def compare(executable, runs, label):
    requests = []
    expected = []
    for run in runs:
        p = run["program"]
        values = [int(event["draws"][0]) for event in run["trace"]]
        seed = run["seed"]
        if isinstance(seed, list) and seed[0] == "integer":
            seed = int(seed[1])
        requests.append(f'{seed} {len(values)} {p["kind"]} {p.get("lo", 0)} {p.get("hi", 0)}')
        expected.append(values)
    result = subprocess.run([executable], input="\n".join(requests) + "\n",
                            text=True, stdout=subprocess.PIPE, check=True)
    if not expected or len(expected) != len(result.stdout.splitlines()):
        raise ValueError("missing output")
    for req, row, line in zip(requests, expected, result.stdout.splitlines()):
        actual = list(map(int, line.split()))
        if row != actual:
            raise ValueError((req, row, actual))
    print(f"{label} under rustc: {len(expected)} runs, {sum(map(len, expected))} matching draws")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("executable")
    parser.add_argument("--fresh", action="store_true")
    args = parser.parse_args()
    compare(args.executable, frozen(), "Frozen")
    if args.fresh:
        compare(args.executable, fresh(), "Fresh")
