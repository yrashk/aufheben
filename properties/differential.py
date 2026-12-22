"""Hegel-generated program and seed differential test, with an isolated Racket worker."""
import argparse
import json
from pathlib import Path
import secrets
import subprocess

import reference as ref
import oracle
from reference import g, h

ROOT = Path(__file__).resolve().parent
ORIGINAL = ("boolean", "integer", "wide", "dependent", "list", "threshold", "even", "sum")


EXTENDED = ("flags", "palette", "product", "branch", "records", "nested", "mapped", "mapped-even")
VALUES = ("weighted", "binary", "text", "permutation", "subsequence", "dict",
          "unique", "set", "flatmap", "filter")
FAMILIES = ORIGINAL + EXTENDED + VALUES + ("float32", "float64")


def program(tc, family):
    def num(lo, hi):
        return tc.draw(g.integers(lo, hi))

    if family in ("float32", "float64"):
        p = dict(kind="float", width=int(family[-2:]))
        mode = num(0, 3)
        if mode == 1:
            p.update(lo=num(-10000, 0), hi=num(0, 10000))
        elif mode == 2:
            p.update(lo=num(1, 100), hi=num(101, 10000))
        elif mode == 3:
            p.update(lo=num(-10000, -101), hi=num(-100, -1))
        return p
    if family == "weighted":
        return dict(kind=family, p=num(0, 1000) / 1000)
    if family in ("binary", "text"):
        a = num(0, 5)
        p = dict(kind=family, minimum=a, maximum=num(a, 32))
        if family == "text":
            p["alphabet"] = tc.draw(g.sampled_from([
                "abc", "0", "01", "β🔥a\x00", "012azAZβ🙂", " !#%", "abc123XYZ",
                "".join(map(chr, range(330))),
            ]))
        return p

    if family in ("permutation", "subsequence", "dict"):
        n = num(1, 10)
        p = dict(kind=family, values=[f"v{i}" for i in range(n)])
        if family != "permutation":
            a = num(0, n)
            p.update(minimum=a, maximum=num(a, n))
        return p
    if family in ("unique", "set"):
        a = num(0, 3)
        return dict(kind=family, lo=num(-20, -4), hi=num(4, 20), minimum=a, maximum=num(a, 8))
    if family == "filter":
        return dict(kind=family, lo=num(-50, -5), hi=num(5, 50), divisor=num(2, 10))
    if family == "flatmap":
        return dict(kind=family, lo=0, hi=num(1, 10))

    def sample():
        size = num(1, 8)
        return dict(kind="sample", values=[f"v{i}" for i in range(size)])

    def leaf():
        tag = num(0, 4)
        if tag == 0:
            return dict(kind="boolean")
        if tag == 1:
            return dict(kind="integer", lo=num(-20, 0), hi=num(0, 20))
        if tag == 2:
            return sample()
        if tag == 3:
            return dict(kind="constant", value=num(-20, 20))
        return dict(kind="affine", lo=-9, hi=9, scale=num(1, 5), offset=num(-9, 9))

    def sequence(element):
        minimum = num(0, 2)
        return dict(kind="sequence", element=element, minimum=minimum, maximum=num(minimum, 6))

    def product():
        return dict(kind="tuple", parts=[leaf() for _ in range(num(2, 5))])

    if family == "flags":
        return sequence(dict(kind="boolean"))
    if family == "palette":
        return sequence(sample())
    if family == "product":
        return product()
    if family == "branch":
        return dict(kind="branch", parts=[leaf(), product(), sequence(leaf())])
    if family == "records":
        return sequence(product())
    if family == "nested":
        return dict(kind="tuple", parts=[sequence(leaf()), product(), sequence(leaf())])
    if family in ("mapped", "mapped-even"):
        width = num(3, 110)
        scale, offset = 2 * num(0, 4) + 1, 2 * num(-20, 20)
        return dict(kind="affine", lo=-width, hi=width, scale=scale, offset=offset,
                    even_only=family == "mapped-even", fail_at=offset + num(1, width * scale))
    if family == "boolean":
        return dict(kind="boolean")
    if family == "wide":
        bits = num(9, 63)
        return dict(kind="integer", lo=-(1 << bits), hi=(1 << bits) - 1)
    if family in ("threshold", "even"):
        width = num(2, 120)
        return dict(kind="integer", lo=-width, hi=width, fail_at=num(1, width),
                    even_only=family == "even")
    if family == "sum":
        hi = num(1, 10)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=num(1, 6),
                    fail_at=num(1, hi))
    lo = num(-100, 50)
    hi = num(lo, 100)
    if family == "list":
        minimum = num(0, 3)
        return dict(kind="list", lo=lo, hi=hi, minimum=minimum, maximum=num(minimum, 7))
    return dict(kind=family, lo=lo, hi=hi)


BUDGETS = (1, 2, 3, 8, 9, 10, 11, 12, 31, 32, 33, 64)


def draw(tc, family, salt, vary_budget=False):
    # Salt edge-biased draws to avoid repeatedly testing seed 0 across campaigns.
    case = dict(program=program(tc, family), seed=tc.draw(g.integers(0, 2**64 - 1)) ^ salt)
    if vary_budget:
        case["budget"] = tc.draw(g.sampled_from(BUDGETS))
    return case


def difference(a, b, path=""):
    if type(a) is not type(b):
        return path, a, b
    if isinstance(a, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a or k not in b:
                return path + "." + k, a.get(k, "missing"), b.get(k, "missing")
            d = difference(a[k], b[k], path + "." + k)
            if d:
                return d
    elif isinstance(a, list):
        for i, (x, y) in enumerate(zip(a, b)):
            d = difference(x, y, f"{path}[{i}]")
            if d:
                return d
        if len(a) != len(b):
            return path + ".length", len(a), len(b)
    elif a != b:
        return path, a, b


def compare(expected, actual):
    if "error" in actual:
        return dict(category="worker", error=actual["error"])
    for i, (x, y) in enumerate(zip(expected["trace"], actual["trace"])):
        diff = difference(x, y)
        if diff:
            key, rust, racket = diff
            return dict(category=x["phase"] + ":" + key.split("[")[0], call=i, field=key,
                        rust=rust, racket=racket, rust_draws=x["draws"], racket_draws=y["draws"])
    if len(expected["trace"]) != len(actual["trace"]):
        return dict(category="length", rust=len(expected["trace"]), racket=len(actual["trace"]))
    diff = difference(expected["result"], actual["result"])
    if diff:
        key, rust, racket = diff
        return dict(category="result" + key, rust=rust, racket=racket)


class Campaign:
    def __init__(self, worker, control=False):
        self.worker = worker
        self.control = control
        self.cache = {}

    def check(self, case):
        key = json.dumps(case, sort_keys=True)
        if key not in self.cache:
            p, seed = case["program"], case["seed"]
            budget = case.get("budget", ref.OPTIONS["test_cases"])
            run = oracle.record(p, seed, budget)
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            request = ref.encode(dict(case, budget=budget))
            print(json.dumps(request), file=self.worker.stdin, flush=True)
            actual = json.loads(self.worker.stdout.readline())
            if self.control and p["kind"] == "integer" and p["hi"] >= 5:
                actual["trace"][0]["choice_nodes"][0]["was_forced"] = True
            self.cache[key] = compare(expected, actual)
        return self.cache[key]


class Divergence(Exception):
    pass


def exercise(campaign, family, salt, count, vary_budget=False):
    cases = []
    groups = {}
    settings = dict(seed=salt, test_cases=count, database=None, print_blob=False,
                    suppress_health_check=[h.HealthCheck.too_slow])

    def collect(tc):
        case = draw(tc, family, salt, vary_budget)
        cases.append(case)
        mismatch = campaign.check(case)
        if mismatch:
            groups.setdefault(mismatch["category"], []).append(case)

    h.run(collect, **settings, phases=[h.Phase.generate])
    findings = []
    for category, failures in groups.items():
        # Recreate the outer stream. Only this kind of divergence is a
        # failure, so shrinking cannot trade it for a different failure.
        attempts = 0

        def prop(tc):
            nonlocal attempts
            attempts += 1
            case = draw(tc, family, salt, vary_budget)
            mismatch = campaign.check(case)
            if mismatch and mismatch["category"] == category:
                raise Divergence(case)

        try:
            h.run(prop, **settings, phases=ref.PHASES)
        except Divergence as exc:
            small = exc.args[0]
            findings.append(dict(first=failures[0], reduced=small, attempts=attempts,
                                 difference=campaign.check(small), occurrences=len(failures)))
        else:
            raise RuntimeError(f"could not reproduce {category}")
    return dict(family=family, cases=len(cases), failures=sum(map(len, groups.values())),
                findings=findings, inputs=cases)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seed", type=int, default=secrets.randbits(64))
    parser.add_argument("--cases", type=int, default=40)
    parser.add_argument("--family", choices=FAMILIES, action="append")
    parser.add_argument("--extended", action="store_true", help="only new generator families")
    parser.add_argument("--out", type=Path, default=Path("campaign.json"))
    parser.add_argument("--vary-budget", action="store_true",
                        help="generate an inner case count per program")
    parser.add_argument("--control", action="store_true")
    replay = parser.add_mutually_exclusive_group()
    replay.add_argument("--replay", type=Path, help="rerun minimized witnesses")
    replay.add_argument("--replay-all", type=Path, help="rerun every generated input")
    parser.add_argument("--export", type=Path, help="save a v2 reference corpus during replay")
    args = parser.parse_args()
    if (h.__version__, h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("wrong oracle versions")
    if not (0 <= args.seed < 2**64) or args.cases < 1:
        parser.error("expected u64 seed and positive case count")
    if args.export and not (args.replay or args.replay_all):
        parser.error("--export requires replay")
    if not (args.replay or args.replay_all):
        print("Campaign seed", args.seed, flush=True)
    report = dict(seed=args.seed, cases=args.cases, control=args.control, batches=[],
                  hegeltest=h.__version__, libhegel=h._native.version())
    with subprocess.Popen(["racket", str(ROOT.parent / "implementations" / "racket" / "worker.rkt")], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        campaign = Campaign(worker, args.control)
        if args.replay or args.replay_all:
            prior = json.loads((args.replay or args.replay_all).read_text())
            batches = prior["batches"]
            if args.replay_all:
                inputs = [x for b in batches for x in b["inputs"]]
            else:
                inputs = [f["reduced"] for b in batches for f in b["findings"]]
            if not inputs:
                parser.error("report contains no selected inputs")
            mismatches = 0
            for case in inputs:
                diff = campaign.check(case)
                if diff:
                    print(case, diff)
                    mismatches += 1
            print(len(inputs), "replays,", mismatches, "differences")
            if args.export:
                corpus = ref.corpus(seeds=())
                corpus["runs"] = []
                for x in inputs:
                    budget = x.get("budget", ref.OPTIONS["test_cases"])
                    run = oracle.record(x["program"], x["seed"], budget)
                    if "budget" in x:
                        run["budget"] = budget
                    if "budget" in x or x["program"]["kind"] in {p["kind"] for p in oracle.PROGRAMS}:
                        corpus["schema"] = "oracle-values-1"
                    corpus["runs"].append(run)
                args.export.write_text(json.dumps(ref.encode(corpus), sort_keys=True, indent=2) + "\n")
            return int(bool(mismatches))
        for family in args.family or (EXTENDED if args.extended else FAMILIES):
            salt = (args.seed + FAMILIES.index(family) * 0x9e3779b97f4a7c15) % 2**64
            batch = exercise(campaign, family, salt, args.cases, args.vary_budget)
            report["batches"].append(batch)
            args.out.write_text(json.dumps(report, indent=2) + "\n")
            print(family, batch["failures"], "/", batch["cases"], "mismatches", flush=True)
        return int(any(b["failures"] for b in report["batches"]))


if __name__ == "__main__":
    raise SystemExit(main())
