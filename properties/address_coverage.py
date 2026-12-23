"""Generate one Hegel probe per IPv4 prefix and audit address branch coverage."""
import argparse
import json
from pathlib import Path

import oracle
from reference import h, g
from recheck import cases


def prefixes(seed):
    examples = []

    def draw(tc):
        prefix = len(examples)
        host = 32 - prefix
        base = tc.draw(g.integers(0, 2**32 - 1)) >> host << host
        case = dict(program=dict(kind="ipv4", base=base, prefix=prefix),
                    seed=tc.draw(g.integers(0, 2**64 - 1)) ^ seed,
                    budget=tc.draw(g.sampled_from([10, 11, 33, 64])))
        examples.append(dict(case=case))

    h.run(draw, test_cases=33, seed=seed, database=None, print_blob=False,
          phases=[h.Phase.generate], suppress_health_check=[h.HealthCheck.too_slow])
    return dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=seed, examples=examples)


def branches(p, nodes):
    values = iter(node["value"] for node in nodes)
    if p["kind"] == "uuid":
        yield "version", p["version"]
        if p["allow_nil"]:
            yield "nil", next(values)
    elif "base" in p:
        yield "prefix", p["prefix"]
    else:
        family = p["kind"]
        if p.get("mixed"):
            family = "ipv6" if next(values) else "ipv4"
            yield "mixed", family
        if next(values):
            yield family, next(values)
        else:
            yield "unrestricted", family


def audit(paths):
    families = {"ipv4", "ipv6"}
    missing = dict(prefix=set(range(33)), version=set(range(6)), nil={True, False},
                   mixed=families.copy(), unrestricted=families.copy(),
                   ipv4=set(range(24)), ipv6=set(range(20)))
    count = calls = 0
    for path in paths:
        for _, case in cases(json.loads(path.read_text()), None):
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            if len(run["trace"]) != case["budget"] or run["result"] != {"status": "pass"}:
                raise ValueError(("incomplete generation", case))
            count += 1
            for event in run["trace"]:
                calls += 1
                for key, value in branches(p, event["choice_nodes"]):
                    missing[key].discard(value)
    if any(missing.values()):
        raise ValueError(("uncovered address branches", missing))
    print(f"{count} programs, {calls} callbacks, all tracked address branches observed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=1452047)
    parser.add_argument("--out", type=Path)
    parser.add_argument("campaigns", nargs="*", type=Path)
    args = parser.parse_args()
    if args.out:
        args.out.write_text(json.dumps(prefixes(args.seed), indent=2) + "\n")
    if args.campaigns:
        audit(args.campaigns)
    elif not args.out:
        parser.error("supply --out or at least one campaign")
