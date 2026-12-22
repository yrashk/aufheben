"""Original binding checks for BEAM and signed byte boundaries."""
import argparse
import json
from pathlib import Path

from int32 import DEFAULT, ROOT, cases, check, oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--byte-window", action="store_true")
    args = parser.parse_args()
    cache = args.cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned Python oracle")
    path, family, count = (("byte-window", "integer-byte-window", 192) if args.byte_window else
                           ("elixir-scalars", "integer-tag-window", 96))
    data = json.loads((ROOT / f"properties/reports/{path}.json").read_text())
    inputs = [case for _, case in cases(data, [family])]
    if len(inputs) != count:
        raise RuntimeError("missing boundary cases")
    runs = [(x, oracle.record(x["program"], x["seed"], x["budget"])) for x in inputs]
    report = {}
    histories = {}
    for name in ("rust", "elixir", "erlang", "odin"):
        rows = []
        report[name] = check(name, cache, runs, lambda *row: rows.append(row))
        histories[name] = rows
    report["erlang_vs_odin"] = {
        mode: sum(a == b for (m, a, _), (_, b, _) in
                  zip(histories["erlang"], histories["odin"], strict=True) if m == mode)
        for mode in ("run", "replay")
    }
    report["elixir"]["counts"]["duplicate_final_replay"] = sum(
        actual == dict(target, trace=target["trace"] * 2)
        for mode, actual, target in histories["elixir"] if mode == "replay"
    )
    if args.byte_window:
        case = dict(program=dict(kind="integer", lo=-129, hi=-128,
                                 fail_at=-128, fail_through=-128), seed=0, budget=2)
        run = oracle.record(case["program"], case["seed"], case["budget"])
        reduced = dict(request=case, blob=run["result"]["blob"])
        for name in histories:
            rows = []
            check(name, cache, [(case, run)], lambda *row: rows.append(row))
            reduced[name] = {mode: [event["draws"] for event in actual["trace"]]
                             for mode, actual, _ in rows}
        report["reduced"] = reduced
    print(json.dumps(report, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
