"""Compare unmodified Lean with both its own 0.43.1 core and the 0.53.8 oracle."""
import argparse
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile

from int32 import DEFAULT, ROOT, cases, check, oracle
from prepare import verify


def direct(cache, inputs):
    width = max(17, max((abs(x["program"][k]).bit_length() + 8) // 8
                        for x in inputs for k in ("lo", "hi")))
    lib = cache / "libhegel-0.43.1.a"
    verify(lib, "636277ef6c0a1520abeffc303f58fdf1683f0dba048afd76494a346bb366e2d8")
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        header = Path(tmp) / "hegel.h"
        with tarfile.open(cache / "nassersala.tar.gz") as archive:
            member = next(m for m in archive if m.name.endswith(
                "/macos-arm64/CHegel.framework/Versions/A/Headers/hegel.h"))
            header.write_bytes(archive.extractfile(member).read())
        verify(header, "39fe7b089ecb0aea5638bb28b50adfb59de4ecd86cc46fb9d71ced3428709add")
        exe = Path(tmp) / "control"
        subprocess.run(["cc", f"-DWIDTH={width}", "-I", tmp, ROOT / "baselines/workers/lean_seam.c", lib,
                        "-lm", "-ldl", "-lpthread", "-o", exe], check=True)
        lines = []
        for x in inputs:
            bounds = [x["program"][k].to_bytes(width, "little", signed=True).hex() for k in ("lo", "hi")]
            lines.append(f"{x['seed']} {x['budget']} {' '.join(bounds)}\n")
        rows = subprocess.check_output([exe], input="".join(lines), text=True).splitlines()
    return [[int.from_bytes(bytes.fromhex(s), "little", signed=True)
             for s in row.split()] for row in rows]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned Python oracle")
    reports = ROOT / "properties/reports"
    data = json.loads((reports / "lean-seam.json").read_text())
    inputs = [x for _, x in cases(data, ["integer-i128-seam"])]
    if len(inputs) != 192:
        raise ValueError("incomplete input set")
    edge = 1 << 127
    probe = dict(program=dict(kind="integer", lo=edge-1, hi=edge), seed=0, budget=1)

    def ref(x):
        return oracle.record(x["program"], x["seed"], x["budget"])

    observed = []

    def record(mode, actual, expected):
        if mode == "run":
            observed.append([event["draws"][0] for event in actual["trace"]])

    result = check("lean", cache, [(x, ref(x)) for x in inputs], record)
    check("lean", cache, [(probe, ref(probe))], record)
    control = direct(cache, inputs + [probe])
    for x, line, draws in zip(inputs + [probe], control, observed, strict=True):
        if len(line) != x["budget"] or line != draws:
            raise ValueError((x, line, draws))
    result["direct_core"] = dict(version="0.43.1", matches=len(control), calls=sum(map(len, control)))
    result["probe"] = dict(request=probe, original=observed[-1], direct=control[-1],
                           oracle=ref(probe)["trace"][0]["draws"])
    failures = json.loads((reports / "lean-wide-failures.json").read_text())
    runs = [(x, ref(x)) for _, x in cases(failures, ["i128-failure"])]
    if len(runs) < 128:
        raise ValueError("incomplete failure campaign")
    result["failure_campaign"] = check("lean", cache, runs)
    print(json.dumps(result, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
