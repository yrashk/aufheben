"""Original binding checks for integers at the 64-bit BEAM small-integer boundary."""
import argparse
import json
from pathlib import Path

from int32 import DEFAULT, ROOT, cases, check, oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned Python oracle")
    data = json.loads((ROOT / "properties/reports/elixir-scalars.json").read_text())
    inputs = [case for _, case in cases(data, ["integer-tag-window"])]
    if len(inputs) != 96:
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
    print(json.dumps(report, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
